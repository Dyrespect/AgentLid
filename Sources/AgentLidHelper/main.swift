import AgentLidCore
import AppKit
import Carbon.HIToolbox
import ServiceManagement
import SwiftUI

// MARK: - Helper Bridge State & Controller

@MainActor
final class HelperModel: ObservableObject {
    @Published var authorized = false
    @Published var loginItemEnabled = false
    @Published var sleepDisabled = false
    @Published var busy = false
    @Published var statusNote: String?
    @Published var errorMessage: String?

    var onShowWindow: (() -> Void)?
    var onHideWindow: (() -> Void)?

    private var observers: [NSObjectProtocol] = []
    private var wakeObserver: NSObjectProtocol?
    private var watchdogTimer: Timer?
    private var lastHeartbeat: Date?
    private var holdingSleepDisable = false

    func start() {
        refresh()
        installBridgeObservers()
        wakeObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didWakeNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.healIfHolding()
            }
        }
        broadcastStatus()
    }

    private func healIfHolding() {
        guard holdingSleepDisable, PmsetExecutor.isPasswordlessInstalled() else { return }
        if PmsetExecutor.readSystemSleepDisabled() == false {
            handleSetSleepDisabled(true)
        }
    }

    func refresh() {
        authorized = PmsetExecutor.isPasswordlessInstalled()
        loginItemEnabled = (SMAppService.mainApp.status == .enabled)
        sleepDisabled = PmsetExecutor.readSystemSleepDisabled() ?? false
    }

    // MARK: - One-Click Setup ("双击一键配置")

    func runOneClickSetup() {
        guard !busy else { return }
        busy = true
        errorMessage = nil
        statusNote = nil

        let needsRule = !PmsetExecutor.isPasswordlessInstalled()
        DispatchQueue.global(qos: .userInitiated).async {
            let result: PmsetExecutionResult = needsRule
                ? PmsetExecutor.installPasswordless(username: NSUserName())
                : .success

            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    self.busy = false
                    switch result {
                    case .success:
                        do {
                            if SMAppService.mainApp.status != .enabled {
                                try SMAppService.mainApp.register()
                            }
                        } catch {
                            self.statusNote = L10n.pick(
                                zh: "权限已就绪；建议将 AgentLid Helper 拖入「应用程序」文件夹以启用开机静默自启。",
                                en: "Permission is ready. Move AgentLid Helper to /Applications to enable silent launch at login."
                            )
                        }
                        self.refresh()
                        self.broadcastStatus()
                    case .cancelled:
                        break
                    case .failed(let msg):
                        self.errorMessage = msg
                    }
                }
            }
        }
    }

    func uninstallAndRestore() {
        guard !busy else { return }
        NSApp.activate(ignoringOtherApps: true)

        let alert = NSAlert()
        alert.messageText = L10n.pick(zh: "卸载合盖助手并恢复默认？", en: "Uninstall Helper & Restore Defaults?")
        alert.informativeText = L10n.pick(
            zh: "将恢复系统正常合盖休眠、删除 \(SudoersRule.filePath) 并取消开机自启。之后可随时将本应用移到废纸篓。",
            en: "Restores normal lid sleep, removes \(SudoersRule.filePath), and unregisters launch at login. You can then move this app to Trash."
        )
        alert.alertStyle = .warning
        alert.addButton(withTitle: L10n.pick(zh: "确认卸载", en: "Uninstall"))
        alert.addButton(withTitle: L10n.pick(zh: "取消", en: "Cancel"))
        guard alert.runModal() == .alertFirstButtonReturn else { return }

        busy = true
        errorMessage = nil
        stopWatchdog()
        holdingSleepDisable = false

        DispatchQueue.global(qos: .userInitiated).async {
            if PmsetExecutor.isPasswordlessInstalled() {
                _ = PmsetExecutor.runSudoNonInteractive(disableSleep: false)
            }
            let removeRes = PmsetExecutor.isPasswordlessInstalled()
                ? PmsetExecutor.removePasswordless()
                : .success

            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    self.busy = false
                    try? SMAppService.mainApp.unregister()
                    self.refresh()
                    self.broadcastStatus()
                    if case .failed(let msg) = removeRes {
                        self.errorMessage = msg
                    } else {
                        NSApp.terminate(nil)
                    }
                }
            }
        }
    }

    func hideToBackground() {
        onHideWindow?()
    }

    func shutdownCleanly() {
        stopWatchdog()
        if holdingSleepDisable && PmsetExecutor.isPasswordlessInstalled() {
            _ = PmsetExecutor.runSudoNonInteractive(disableSleep: false)
            holdingSleepDisable = false
        }
    }

    // MARK: - DistributedNotificationCenter Bridge (App Sandbox Safe)

    private func installBridgeObservers() {
        let dnc = DistributedNotificationCenter.default()

        observers.append(dnc.addObserver(forName: HelperBridgeProtocol.ping, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.refresh()
                self?.broadcastStatus()
            }
        })

        observers.append(dnc.addObserver(forName: HelperBridgeProtocol.enableSleepDisable, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.handleSetSleepDisabled(true)
            }
        })

        observers.append(dnc.addObserver(forName: HelperBridgeProtocol.disableSleepDisable, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.handleSetSleepDisabled(false)
            }
        })

        observers.append(dnc.addObserver(forName: HelperBridgeProtocol.heartbeat, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.lastHeartbeat = Date()
                self?.healIfHolding()
            }
        })

        observers.append(dnc.addObserver(forName: HelperBridgeProtocol.openSetup, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.refresh()
                self?.onShowWindow?()
            }
        })
    }

    private func handleSetSleepDisabled(_ disable: Bool) {
        guard PmsetExecutor.isPasswordlessInstalled() else {
            authorized = false
            post(HelperBridgeProtocol.statusNeedsAuth)
            return
        }

        DispatchQueue.global(qos: .userInitiated).async {
            let ok = PmsetExecutor.runSudoNonInteractive(disableSleep: disable)
            let actual = PmsetExecutor.readSystemSleepDisabled() ?? disable

            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    self.authorized = PmsetExecutor.isPasswordlessInstalled()
                    self.sleepDisabled = actual
                    if ok {
                        self.holdingSleepDisable = disable
                        if disable {
                            self.lastHeartbeat = Date()
                            self.startWatchdog()
                            self.post(HelperBridgeProtocol.statusReadyOn)
                        } else {
                            self.stopWatchdog()
                            self.post(HelperBridgeProtocol.statusReadyOff)
                        }
                    } else {
                        self.post(HelperBridgeProtocol.statusError)
                    }
                }
            }
        }
    }

    private func broadcastStatus() {
        guard authorized else {
            post(HelperBridgeProtocol.statusNeedsAuth)
            return
        }
        post(sleepDisabled ? HelperBridgeProtocol.statusReadyOn : HelperBridgeProtocol.statusReadyOff)
    }

    private func post(_ name: Notification.Name) {
        DistributedNotificationCenter.default().postNotificationName(
            name,
            object: nil,
            userInfo: nil,
            deliverImmediately: true
        )
    }

    // MARK: - 35s Dead-Man Watchdog (Never Leave Sleep Disabled if AgentLid Exits Unexpectedly)

    private func startWatchdog() {
        stopWatchdog()
        let timer = Timer(timeInterval: 5, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.checkWatchdog() }
        }
        RunLoop.main.add(timer, forMode: .common)
        watchdogTimer = timer
    }

    private func stopWatchdog() {
        watchdogTimer?.invalidate()
        watchdogTimer = nil
    }

    private func checkWatchdog() {
        guard holdingSleepDisable, let last = lastHeartbeat else { return }
        if Date().timeIntervalSince(last) > HelperBridgeProtocol.watchdogTimeout {
            handleSetSleepDisabled(false)
        }
    }
}

// MARK: - Native SwiftUI Setup Window

struct HelperSetupView: View {
    @ObservedObject var model: HelperModel

    var body: some View {
        VStack(spacing: 18) {
            VStack(spacing: 8) {
                Image(nsImage: NSApp.applicationIconImage)
                    .resizable()
                    .frame(width: 68, height: 68)

                Text("AgentLid Helper")
                    .font(.system(size: 18, weight: .semibold))

                Text(L10n.pick(
                    zh: "为 Mac App Store 版 AgentLid 提供真·合盖不休眠桥接",
                    en: "Enables true closed-display mode for AgentLid from the Mac App Store"
                ))
                .font(.system(size: 12.5))
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.top, 4)

            VStack(spacing: 0) {
                ChecklistRow(
                    done: model.authorized,
                    title: L10n.pick(zh: "系统合盖电源权限", en: "Closed-Display Permission"),
                    detail: L10n.pick(
                        zh: "仅放行 pmset -a disablesleep 0/1，经 visudo 校验",
                        en: "Permits only pmset -a disablesleep 0/1 via visudo"
                    )
                )
                Divider().padding(.leading, 40)
                ChecklistRow(
                    done: model.loginItemEnabled,
                    title: L10n.pick(zh: "开机静默后台桥接", en: "Silent Background Launch"),
                    detail: L10n.pick(
                        zh: "无程序坞图标、无菜单栏占用，随系统自动待命",
                        en: "Zero Dock or menu bar clutter, ready automatically"
                    )
                )
            }
            .background(Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .strokeBorder(Color.primary.opacity(0.08), lineWidth: 0.5)
            )

            if let note = model.statusNote {
                Text(note)
                    .font(.system(size: 11.5))
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
            }

            if let err = model.errorMessage {
                Text(err)
                    .font(.system(size: 11.5))
                    .foregroundStyle(.red)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Spacer(minLength: 4)

            if model.authorized {
                VStack(spacing: 10) {
                    Label(
                        L10n.pick(zh: "全部配置完成 · 已与 AgentLid 自动联通", en: "All Set · Connected to AgentLid"),
                        systemImage: "checkmark.circle.fill"
                    )
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(.green)

                    HStack(spacing: 10) {
                        Button(L10n.pick(zh: "卸载并恢复默认…", en: "Uninstall…")) {
                            model.uninstallAndRestore()
                        }
                        .controlSize(.large)

                        Button(L10n.pick(zh: "隐藏到后台运行", en: "Run in Background")) {
                            model.hideToBackground()
                        }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.large)
                        .keyboardShortcut(.defaultAction)
                    }
                }
            } else {
                VStack(spacing: 8) {
                    Button {
                        model.runOneClickSetup()
                    } label: {
                        HStack(spacing: 6) {
                            if model.busy {
                                ProgressView().controlSize(.small)
                            }
                            Text(L10n.pick(zh: "一键完成配置", en: "One-Click Setup"))
                                .fontWeight(.semibold)
                        }
                        .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.large)
                    .disabled(model.busy)
                    .keyboardShortcut(.defaultAction)

                    Text(L10n.pick(
                        zh: "点击后验证一次开机密码或触控 ID 即自动配好，之后无需再打开本窗口。",
                        en: "Authenticate once with Touch ID or password. Everything configures automatically."
                    ))
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                }
            }
        }
        .padding(24)
        .frame(width: 416, height: 390)
        .onAppear { model.refresh() }
    }
}

private struct ChecklistRow: View {
    let done: Bool
    let title: String
    let detail: String

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: done ? "checkmark.circle.fill" : "circle")
                .font(.system(size: 18))
                .foregroundStyle(done ? Color.green : Color.secondary.opacity(0.6))
                .frame(width: 22)

            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.system(size: 13, weight: .medium))
                Text(detail)
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 11)
    }
}

// MARK: - App Delegate

@MainActor
final class HelperAppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate {
    private let model = HelperModel()
    private var window: NSWindow?

    func applicationDidFinishLaunching(_ notification: Notification) {
        // Single-instance guard: if already running, ask the running helper to show its window and exit.
        if let id = Bundle.main.bundleIdentifier {
            let others = NSRunningApplication.runningApplications(withBundleIdentifier: id)
                .filter { $0.processIdentifier != ProcessInfo.processInfo.processIdentifier }
            if !others.isEmpty {
                DistributedNotificationCenter.default().postNotificationName(
                    HelperBridgeProtocol.openSetup,
                    object: nil,
                    userInfo: nil,
                    deliverImmediately: true
                )
                NSApp.terminate(nil)
                return
            }
        }

        NSApp.setActivationPolicy(.accessory)
        model.onShowWindow = { [weak self] in self?.showSetupWindow() }
        model.onHideWindow = { [weak self] in self?.window?.orderOut(nil) }
        model.start()

        let launchedAsLoginItem = isLaunchedAsLoginItem() || CommandLine.arguments.contains("--background")
        if !(launchedAsLoginItem && model.authorized) {
            showSetupWindow()
        }
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        showSetupWindow()
        return true
    }

    func applicationWillTerminate(_ notification: Notification) {
        model.shutdownCleanly()
    }

    func windowShouldClose(_ sender: NSWindow) -> Bool {
        if model.authorized {
            // Keep running quietly in background once authorized!
            sender.orderOut(nil)
            return false
        }
        NSApp.terminate(nil)
        return true
    }

    private func showSetupWindow() {
        if window == nil {
            let hosting = NSHostingController(rootView: HelperSetupView(model: model))
            let w = NSWindow(contentViewController: hosting)
            w.title = "AgentLid Helper"
            w.styleMask = [.titled, .closable]
            w.isReleasedWhenClosed = false
            w.delegate = self
            w.center()
            window = w
        }
        model.refresh()
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
    }

    private func isLaunchedAsLoginItem() -> Bool {
        guard let event = NSAppleEventManager.shared().currentAppleEvent,
              event.eventID == kAEOpenApplication,
              let prop = event.paramDescriptor(forKeyword: keyAEPropData) else {
            return false
        }
        return prop.enumCodeValue == keyAELaunchedAsLogInItem
    }
}

MainActor.assumeIsolated {
    let app = NSApplication.shared
    let delegate = HelperAppDelegate()
    app.delegate = delegate
    app.run()
}
