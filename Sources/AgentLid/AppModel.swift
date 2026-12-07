import AgentLidCore
import AppKit
import ServiceManagement
@preconcurrency import UserNotifications

@MainActor
final class AppModel: ObservableObject {
    let snapshot: Bool

    @Published var intent = false
    @Published var suspendedForBattery = false
    @Published var busy = false
    @Published var duration: DurationOption = .indefinite
    @Published var autoOffOnReopen = false
    @Published var threshold: Int = 20
    @Published var keepNetworkAlive = true
    @Published var showMenuText = true
    @Published var passwordlessReady = false
    @Published var helperState: HelperConnectionState = .disconnected
    @Published var launchAtLogin = false
    @Published var battery: BatterySnapshot?
    @Published var network = NetworkSnapshot(connected: true, wifi: true)
    @Published var lidClosed = false
    @Published var remainingSeconds: TimeInterval?

    var onOpenClosedDisplayGuide: (() -> Void)?

    static var isAppStoreBuild: Bool {
        #if APP_STORE
        true
        #else
        false
        #endif
    }

    var closedDisplayReady: Bool {
        #if APP_STORE
        helperState.isReady
        #else
        true
        #endif
    }

    private var overrideBattery = false
    private var deadline: Date?
    private var countdownTicker: Timer?
    private var wakeObserver: NSObjectProtocol?
    private let lidSession = LidSessionTracker()

    #if !APP_STORE
    private let power = PowerController.shared
    #else
    private let helperBridge = HelperBridgeClient()
    #endif
    private let wakeKeeper = SystemWakeKeeper()
    private let hotspotKeeper = HotspotKeeper()
    private let batteryMonitor = BatteryMonitor()
    private let lidMonitor = LidMonitor()
    private let networkMonitor = NetworkMonitor()

    private enum Keys {
        static let duration = "agentlid.duration"
        static let autoOffOnReopen = "agentlid.autoOffOnReopen"
        static let threshold = "agentlid.autoOffThreshold"
        static let networkAlive = "agentlid.keepNetworkAlive"
        static let menuText = "agentlid.showMenuText"
    }

    init(snapshot: Bool = false) {
        self.snapshot = snapshot
        guard !snapshot else { return }

        let d = UserDefaults.standard
        if let raw = d.string(forKey: Keys.duration) {
            duration = DurationOption.from(rawKey: raw)
        }
        if d.object(forKey: Keys.autoOffOnReopen) != nil {
            autoOffOnReopen = d.bool(forKey: Keys.autoOffOnReopen)
        }
        if d.object(forKey: Keys.threshold) != nil {
            threshold = d.integer(forKey: Keys.threshold)
        } else {
            threshold = 20
        }
        if d.object(forKey: Keys.networkAlive) != nil {
            keepNetworkAlive = d.bool(forKey: Keys.networkAlive)
        }
        if d.object(forKey: Keys.menuText) != nil {
            showMenuText = d.bool(forKey: Keys.menuText)
        }
    }

    var effectiveActive: Bool {
        intent && !suspendedForBattery
    }

    // MARK: - Lifecycle & System Reconciliation

    func start() {
        guard !snapshot else { return }
        refreshPermissionsAndLoginItem()

        #if !APP_STORE
        if let sysDisabled = power.readSystemSleepDisabled(), sysDisabled {
            if passwordlessReady {
                power.setSleepDisabled(false) { _ in }
            } else {
                intent = true
                syncKeepers()
            }
        }
        #else
        helperBridge.onStateChange = { [weak self] newState in
            guard let self else { return }
            let wasReady = self.helperState.isReady
            self.helperState = newState
            self.passwordlessReady = newState.isReady
            if !wasReady && newState.isReady && self.effectiveActive {
                self.helperBridge.setSleepDisabled(true)
            }
        }
        helperBridge.start()
        helperBridge.ping()
        #endif

        batteryMonitor.onChange = { [weak self] snap in
            self?.handleBattery(snap)
        }
        batteryMonitor.start()

        lidMonitor.onChange = { [weak self] closed in
            guard let self else { return }
            self.lidClosed = closed
            if self.lidSession.handle(lidClosed: closed) {
                self.endBoundedSession(notificationBody: L10n.pick(
                    zh: "检测到重新掀开屏幕，已自动恢复正常休眠。",
                    en: "Lid reopened — normal sleep has been restored."
                ))
            }
        }
        lidMonitor.start()
        if let c = lidMonitor.isClosed {
            lidClosed = c
        }

        networkMonitor.onChange = { [weak self] snap in
            self?.network = snap
        }
        networkMonitor.start()

        wakeObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didWakeNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.reconcileOrHealActiveSession()
            }
        }
    }

    func menuOpened() {
        guard !snapshot else { return }
        refreshPermissionsAndLoginItem()
        reconcileOrHealActiveSession()
    }

    /// Never silently turn off an active user session when inspecting the menu bar or waking from sleep.
    /// If macOS `powerd` resets `SleepDisabled` to 0 across a wake/power-source transition, quietly re-apply it.
    private func reconcileOrHealActiveSession() {
        guard !snapshot else { return }
        #if !APP_STORE
        guard !busy else { return }
        if effectiveActive {
            if let sysDisabled = power.readSystemSleepDisabled(), !sysDisabled, passwordlessReady {
                power.setSleepDisabled(true) { _ in }
            }
            syncKeepers()
        } else if !intent, let sysDisabled = power.readSystemSleepDisabled(), sysDisabled {
            intent = true
            syncKeepers()
        }
        #else
        helperBridge.ping()
        if effectiveActive && helperState.isReady {
            helperBridge.setSleepDisabled(true)
        }
        #endif
    }

    func refreshPermissionsAndLoginItem() {
        guard !snapshot else { return }
        #if !APP_STORE
        passwordlessReady = power.isPasswordlessInstalled()
        #else
        passwordlessReady = helperState.isReady
        #endif
        launchAtLogin = (SMAppService.mainApp.status == .enabled)
    }

    func openClosedDisplayGuide() {
        onOpenClosedDisplayGuide?()
    }

    func checkHelperStatus() {
        guard !snapshot else { return }
        #if APP_STORE
        helperBridge.ping()
        #endif
    }

    func openHelperGuidePage() {
        NSWorkspace.shared.open(HelperBridgeProtocol.helperGuideURL)
    }

    func openInstalledHelperSetup() {
        #if APP_STORE
        helperBridge.openHelperSetup()
        #endif
    }

    // MARK: - User Actions

    func toggle(_ wantOn: Bool) {
        guard !snapshot else {
            intent = wantOn
            suspendedForBattery = false
            return
        }
        applyIntent(wantOn, duration: duration)
    }

    /// Commits a slider drag/click stop. Updates timer live if active, or turns on if currently off.
    func commitDuration(_ option: DurationOption) {
        duration = option
        if !snapshot {
            UserDefaults.standard.set(option.rawKey, forKey: Keys.duration)
        }
        guard !snapshot else { return }

        if effectiveActive {
            armTimer(for: option)
            requestNotificationsIfNeeded()
        } else {
            applyIntent(true, duration: option)
        }
    }

    func setAutoOffOnReopen(_ on: Bool) {
        autoOffOnReopen = on
        if !snapshot {
            UserDefaults.standard.set(on, forKey: Keys.autoOffOnReopen)
            if effectiveActive {
                if on {
                    lidSession.start(lidClosed: lidMonitor.isClosed)
                    requestNotificationsIfNeeded()
                } else {
                    lidSession.cancel()
                }
            }
        }
    }

    func setThreshold(_ value: Int) {
        threshold = value
        if !snapshot {
            UserDefaults.standard.set(value, forKey: Keys.threshold)
            if value > 0 { requestNotificationsIfNeeded() }
            if let snap = battery {
                handleBattery(snap)
            }
        }
    }

    func setKeepNetworkAlive(_ on: Bool) {
        keepNetworkAlive = on
        if !snapshot {
            UserDefaults.standard.set(on, forKey: Keys.networkAlive)
            syncKeepers()
        }
    }

    func setShowMenuText(_ on: Bool) {
        showMenuText = on
        if !snapshot {
            UserDefaults.standard.set(on, forKey: Keys.menuText)
        }
    }

    func setLaunchAtLogin(_ on: Bool) {
        guard !snapshot else {
            launchAtLogin = on
            return
        }
        do {
            if on {
                try SMAppService.mainApp.register()
            } else {
                try SMAppService.mainApp.unregister()
            }
        } catch {
            presentAlert(
                title: L10n.pick(zh: "无法修改开机自启", en: "Could Not Update Login Item"),
                message: L10n.pick(
                    zh: "请将 AgentLid 移至「应用程序」目录后再试（\(error.localizedDescription)）。",
                    en: "Move AgentLid to /Applications and try again (\(error.localizedDescription))."
                )
            )
        }
        refreshPermissionsAndLoginItem()
    }

    #if !APP_STORE
    func setupPasswordless() {
        guard !snapshot, !busy else { return }
        NSApp.activate(ignoringOtherApps: true)
        let alert = NSAlert()
        alert.messageText = L10n.pick(zh: "开启免密一键切换？", en: "Enable One-Click Passwordless Toggle?")
        alert.informativeText = L10n.pick(
            zh: "将在 \(SudoersRule.filePath) 写入仅允许本账号执行「pmset -a disablesleep 0/1」的两条受限规则。\n\n授权一次后，拨动开关毫秒级生效、不再弹密码框；随时可在设置中一键撤回。",
            en: "Writes a narrow rule at \(SudoersRule.filePath) permitting only '/usr/bin/pmset -a disablesleep 0' and '1' for your account.\n\nNo background daemon runs, and you can revoke it anytime from Settings."
        )
        alert.alertStyle = .informational
        alert.addButton(withTitle: L10n.pick(zh: "授权并开启", en: "Authorize"))
        alert.addButton(withTitle: L10n.pick(zh: "取消", en: "Cancel"))
        guard alert.runModal() == .alertFirstButtonReturn else { return }

        busy = true
        power.installPasswordless(username: NSUserName()) { [weak self] result in
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    guard let self else { return }
                    self.busy = false
                    self.refreshPermissionsAndLoginItem()
                    if case .failed(let msg) = result {
                        self.presentAlert(
                            title: L10n.pick(zh: "免密配置未完成", en: "Authorization Failed"),
                            message: msg
                        )
                    }
                }
            }
        }
    }

    func revokePasswordless() {
        guard !snapshot, !busy else { return }
        NSApp.activate(ignoringOtherApps: true)
        let alert = NSAlert()
        alert.messageText = L10n.pick(zh: "撤销免密授权？", en: "Revoke Passwordless Rule?")
        alert.informativeText = L10n.pick(
            zh: "将删除 \(SudoersRule.filePath)。删除后仍可使用，每次切换开关时由系统验证密码或触控 ID。",
            en: "Removes \(SudoersRule.filePath). AgentLid will still work by prompting for macOS administrator authentication when toggling."
        )
        alert.alertStyle = .warning
        alert.addButton(withTitle: L10n.pick(zh: "撤销免密", en: "Revoke"))
        alert.addButton(withTitle: L10n.pick(zh: "保留", en: "Keep"))
        guard alert.runModal() == .alertFirstButtonReturn else { return }

        busy = true
        power.removePasswordless { [weak self] result in
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    guard let self else { return }
                    self.busy = false
                    self.refreshPermissionsAndLoginItem()
                    if case .failed(let msg) = result {
                        self.presentAlert(
                            title: L10n.pick(zh: "未能删除免密配置", en: "Could Not Remove Rule"),
                            message: msg
                        )
                    }
                }
            }
        }
    }
    #endif

    // MARK: - Clean Termination

    func terminateCleanly(completion: @escaping @MainActor @Sendable () -> Void) {
        #if !APP_STORE
        let sysOn = power.readSystemSleepDisabled() ?? false
        guard effectiveActive || (intent && sysOn) else {
            wakeKeeper.allow()
            hotspotKeeper.setRunning(false)
            completion()
            return
        }
        power.setSleepDisabled(false) { [weak self] _ in
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    self?.wakeKeeper.allow()
                    self?.hotspotKeeper.setRunning(false)
                    completion()
                }
            }
        }
        #else
        if helperState.isReady {
            helperBridge.setSleepDisabled(false)
        }
        wakeKeeper.allow()
        hotspotKeeper.setRunning(false)
        completion()
        #endif
    }

    // MARK: - Internal State Transitions

    private var isBelowFloor: Bool {
        guard threshold > 0, let b = battery else { return false }
        return !b.onAC && b.percent < threshold
    }

    private func applyIntent(_ wantOn: Bool, duration: DurationOption) {
        guard !busy else { return }

        #if !APP_STORE
        busy = true
        power.setSleepDisabled(wantOn) { [weak self] result in
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    guard let self else { return }
                    self.busy = false
                    switch result {
                    case .success:
                        self.finishApplyIntent(wantOn, duration: duration)
                    case .cancelled:
                        break
                    case .failed(let msg):
                        self.presentAlert(
                            title: L10n.pick(zh: "未能切换合盖状态", en: "Could Not Toggle Lid Sleep"),
                            message: msg
                        )
                    }
                }
            }
        }
        #else
        finishApplyIntent(wantOn, duration: duration)
        if helperState.isReady {
            helperBridge.setSleepDisabled(wantOn)
        }
        #endif
    }

    private func finishApplyIntent(_ wantOn: Bool, duration: DurationOption) {
        intent = wantOn
        suspendedForBattery = false
        overrideBattery = wantOn && isBelowFloor
        if wantOn {
            armTimer(for: duration)
            if autoOffOnReopen {
                lidSession.start(lidClosed: lidMonitor.isClosed)
            } else {
                lidSession.cancel()
            }
            requestNotificationsIfNeeded()
        } else {
            cancelTimersAndSessions()
        }
        syncKeepers()
    }

    private func armTimer(for option: DurationOption) {
        countdownTicker?.invalidate()
        countdownTicker = nil
        deadline = nil
        remainingSeconds = nil

        if case .minutes(let m) = option {
            let end = Date().addingTimeInterval(TimeInterval(m * 60))
            deadline = end
            remainingSeconds = max(0, end.timeIntervalSinceNow)
            let t = Timer(timeInterval: 15, repeats: true) { [weak self] _ in
                MainActor.assumeIsolated { self?.tickCountdown() }
            }
            RunLoop.main.add(t, forMode: .common)
            countdownTicker = t
        }
    }

    private func tickCountdown() {
        guard let deadline else { return }
        let rem = deadline.timeIntervalSinceNow
        if rem <= 0 {
            endBoundedSession(notificationBody: L10n.pick(
                zh: "设定的保持时长已到，已恢复正常合盖休眠。",
                en: "Timer finished — normal lid sleep restored."
            ))
        } else {
            remainingSeconds = rem
        }
    }

    private func cancelTimersAndSessions() {
        countdownTicker?.invalidate()
        countdownTicker = nil
        deadline = nil
        remainingSeconds = nil
        lidSession.cancel()
    }

    private func endBoundedSession(notificationBody: String) {
        cancelTimersAndSessions()
        guard intent else { return }

        if suspendedForBattery {
            intent = false
            suspendedForBattery = false
            overrideBattery = false
            syncKeepers()
            postNotification(
                title: L10n.pick(zh: "AgentLid 已关闭", en: "AgentLid Turned Off"),
                body: notificationBody
            )
            return
        }

        #if !APP_STORE
        guard !busy else { return }
        busy = true
        power.setSleepDisabled(false) { [weak self] result in
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    guard let self else { return }
                    self.busy = false
                    if case .success = result {
                        self.intent = false
                        self.overrideBattery = false
                        self.syncKeepers()
                        self.postNotification(
                            title: L10n.pick(zh: "AgentLid 已关闭", en: "AgentLid Turned Off"),
                            body: notificationBody
                        )
                    } else if case .failed(let msg) = result {
                        self.presentAlert(
                            title: L10n.pick(zh: "未能自动恢复休眠", en: "Could Not Restore Sleep"),
                            message: msg
                        )
                    }
                }
            }
        }
        #else
        if helperState.isReady {
            helperBridge.setSleepDisabled(false)
        }
        intent = false
        overrideBattery = false
        syncKeepers()
        postNotification(
            title: L10n.pick(zh: "AgentLid 已关闭", en: "AgentLid Turned Off"),
            body: notificationBody
        )
        #endif
    }

    private func handleBattery(_ snap: BatterySnapshot) {
        let powerSourceChanged = (battery != nil && battery?.onAC != snap.onAC)
        battery = snap
        overrideBattery = AutoOffPolicy.shouldKeepOverride(overrideBattery, onAC: snap.onAC)

        let action = AutoOffPolicy.decide(
            intent: intent,
            suspended: suspendedForBattery,
            overridden: overrideBattery,
            percent: snap.percent,
            onAC: snap.onAC,
            threshold: threshold
        )
        if action == .none {
            if powerSourceChanged && effectiveActive {
                reconcileOrHealActiveSession()
            }
            return
        }
        guard !busy else { return }
        let suspending = (action == .suspend)

        #if !APP_STORE
        busy = true
        power.setSleepDisabled(!suspending) { [weak self] result in
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    guard let self else { return }
                    self.busy = false
                    guard case .success = result else { return }
                    self.finishBatteryTransition(suspending: suspending)
                }
            }
        }
        #else
        if helperState.isReady {
            helperBridge.setSleepDisabled(!suspending)
        }
        finishBatteryTransition(suspending: suspending)
        #endif
    }

    private func finishBatteryTransition(suspending: Bool) {
        suspendedForBattery = suspending
        syncKeepers()
        if suspending {
            postNotification(
                title: L10n.pick(zh: "低电量自动恢复休眠", en: "Paused for Low Battery"),
                body: L10n.pick(
                    zh: "电量已低于 \(threshold)%，已恢复正常休眠以保护电池。",
                    en: "Battery dropped below \(threshold)%. Normal sleep restored."
                )
            )
        } else {
            postNotification(
                title: L10n.pick(zh: "已恢复后台运行", en: "AgentLid Resumed"),
                body: L10n.pick(
                    zh: "已接通电源且电量回升，继续保持后台运行。",
                    en: "Charging — background operation resumed."
                )
            )
        }
    }

    private func syncKeepers() {
        if effectiveActive {
            wakeKeeper.prevent()
            hotspotKeeper.setRunning(keepNetworkAlive)
        } else {
            wakeKeeper.allow()
            hotspotKeeper.setRunning(false)
        }
    }

    // MARK: - Localized Display Copy

    var menuBarSymbol: String {
        if suspendedForBattery { return "battery.25percent" }
        return effectiveActive ? "bolt.horizontal.circle.fill" : "laptopcomputer"
    }

    var menuBarText: String {
        guard showMenuText else { return "" }
        if suspendedForBattery {
            return L10n.pick(zh: "低电暂停", en: "Low")
        }
        guard effectiveActive else { return "" }
        if let rem = remainingSeconds {
            return DurationFormat.compact(rem)
        }
        if autoOffOnReopen {
            return lidClosed
                ? L10n.pick(zh: "合盖中", en: "Lid")
                : L10n.pick(zh: "掀开停", en: "Lid")
        }
        return L10n.pick(zh: "运行中", en: "On")
    }

    var headerDetailText: String {
        let batteryPart = battery.map { b in
            b.onAC
                ? L10n.pick(zh: "电源 \(b.percent)%", en: "AC \(b.percent)%")
                : L10n.pick(zh: "电池 \(b.percent)%", en: "Battery \(b.percent)%")
        }
        if suspendedForBattery {
            return L10n.pick(
                zh: "电量低于 \(threshold)% 已暂停 · 插电恢复",
                en: "Paused below \(threshold)% · Plug in to resume"
            )
        }
        if effectiveActive {
            let main: String
            if let rem = remainingSeconds {
                main = L10n.pick(
                    zh: "剩余 \(DurationFormat.compact(rem))",
                    en: "\(DurationFormat.compact(rem)) left"
                )
            } else if autoOffOnReopen {
                main = lidClosed
                    ? L10n.pick(zh: "合盖中 · 掀开即恢复", en: "Lid closed · Auto-off on open")
                    : L10n.pick(zh: "合盖后掀开即恢复", en: "Auto-off on reopen")
            } else {
                main = closedDisplayReady
                    ? L10n.pick(zh: "合盖保持运行", en: "Running with lid closed")
                    : L10n.pick(zh: "开盖保持唤醒", en: "Keeping Mac awake")
            }
            return [main, batteryPart].compactMap { $0 }.joined(separator: " · ")
        }
        let netPart = network.connected
            ? L10n.pick(zh: "网络在线", en: "Online")
            : L10n.pick(zh: "未连网络", en: "Offline")
        return [batteryPart, netPart].compactMap { $0 }.joined(separator: " · ")
    }

    // MARK: - Notifications & Alerts

    private func requestNotificationsIfNeeded() {
        guard Bundle.main.bundleIdentifier != nil else { return }
        guard threshold > 0 || duration != .indefinite || autoOffOnReopen else { return }
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { _, _ in }
    }

    private func postNotification(title: String, body: String) {
        guard Bundle.main.bundleIdentifier != nil else { return }
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        content.sound = .default
        let req = UNNotificationRequest(identifier: UUID().uuidString, content: content, trigger: nil)
        UNUserNotificationCenter.current().add(req)
    }

    private func presentAlert(title: String, message: String) {
        NSApp.activate(ignoringOtherApps: true)
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = message
        alert.alertStyle = .warning
        alert.addButton(withTitle: L10n.pick(zh: "好", en: "OK"))
        alert.runModal()
    }
}
