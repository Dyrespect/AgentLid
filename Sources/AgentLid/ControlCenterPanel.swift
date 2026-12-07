import AgentLidCore
import AppKit
import Combine
import SwiftUI

/// Non-activating floating panel matching Apple Control Center popovers (Wi‑Fi / Bluetooth / Sound).
/// Accepts key events (so switches render active tint and Esc dismisses) without deactivating your frontmost app.
final class ControlCenterPanel: NSPanel {
    var onEscape: (() -> Void)?

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }

    override func cancelOperation(_ sender: Any?) {
        onEscape?()
    }
}

/// Manages the macOS menu bar item, macOS 27 expanded-interface lifecycle, real Liquid Glass container,
/// and the native grouped Settings window.
@MainActor
final class StatusBarController: NSObject {
    private let model: AppModel
    private let statusItem: NSStatusItem
    private let panel: ControlCenterPanel
    private let hostingView: NSHostingView<AnyView>
    private var settingsWindow: NSWindow?
    private var guideWindow: NSWindow?
    private var cancellables = Set<AnyCancellable>()
    private var globalMonitor: Any?
    private var localMonitor: Any?
    private var isShown = false

    private static let cornerRadius: CGFloat = 24
    private static let menuBarGap: CGFloat = 6

    init(model: AppModel) {
        self.model = model
        self.statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        self.statusItem.autosaveName = "AgentLid"

        self.panel = ControlCenterPanel(
            contentRect: NSRect(x: 0, y: 0, width: 296, height: 340),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        self.hostingView = NSHostingView(rootView: AnyView(EmptyView()))
        super.init()

        setupPanel()
        setupStatusItem()
        observeModel()
        model.onOpenClosedDisplayGuide = { [weak self] in
            self?.openGuideWindow()
        }
    }

    // MARK: - Setup

    private func setupPanel() {
        panel.level = .popUpMenu
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.isMovable = false
        panel.isReleasedWhenClosed = false
        panel.hidesOnDeactivate = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        panel.onEscape = { [weak self] in self?.requestDismiss() }

        let root = MenuContent(
            model: model,
            onOpenSettings: { [weak self] in self?.openSettingsWindow() },
            onQuit: { [weak self] in
                self?.requestDismiss()
                NSApp.terminate(nil)
            }
        )
        hostingView.rootView = AnyView(root)
        hostingView.wantsLayer = true
        hostingView.layer?.backgroundColor = NSColor.clear.cgColor

        if #available(macOS 26.0, *) {
            let glass = NSGlassEffectView()
            glass.style = .regular
            glass.cornerRadius = Self.cornerRadius
            glass.contentView = hostingView
            panel.contentView = glass
        } else {
            let visual = NSVisualEffectView()
            visual.material = .popover
            visual.blendingMode = .behindWindow
            visual.state = .active
            visual.wantsLayer = true
            visual.layer?.cornerRadius = Self.cornerRadius
            visual.layer?.masksToBounds = true
            hostingView.translatesAutoresizingMaskIntoConstraints = false
            visual.addSubview(hostingView)
            NSLayoutConstraint.activate([
                hostingView.leadingAnchor.constraint(equalTo: visual.leadingAnchor),
                hostingView.trailingAnchor.constraint(equalTo: visual.trailingAnchor),
                hostingView.topAnchor.constraint(equalTo: visual.topAnchor),
                hostingView.bottomAnchor.constraint(equalTo: visual.bottomAnchor),
            ])
            panel.contentView = visual
        }
    }

    private func setupStatusItem() {
        updateStatusButton()
        if #available(macOS 27.0, *) {
            // Native macOS 27 menu bar expanded-interface tracking (identical to Wi‑Fi / Bluetooth / Sound)
            statusItem.expandedInterfaceDelegate = self
        } else if let button = statusItem.button {
            button.target = self
            button.action = #selector(toggleLegacy)
        }
    }

    private func observeModel() {
        model.objectWillChange
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                DispatchQueue.main.async {
                    self?.updateStatusButton()
                    if self?.isShown == true {
                        self?.repositionPanel(animated: false)
                    }
                }
            }
            .store(in: &cancellables)
    }

    private func updateStatusButton() {
        guard let button = statusItem.button else { return }
        let sym = NSImage(systemSymbolName: model.menuBarSymbol, accessibilityDescription: "AgentLid")
        let cfg = NSImage.SymbolConfiguration(pointSize: 14, weight: .regular)
        let configured = sym?.withSymbolConfiguration(cfg) ?? sym
        configured?.isTemplate = true
        button.image = configured
        button.imagePosition = model.menuBarText.isEmpty ? .imageOnly : .imageLeading

        if model.menuBarText.isEmpty {
            button.title = ""
            button.attributedTitle = NSAttributedString(string: "")
        } else {
            let font = NSFont.monospacedDigitSystemFont(ofSize: 12, weight: .medium)
            button.attributedTitle = NSAttributedString(
                string: " \(model.menuBarText)",
                attributes: [.font: font]
            )
        }
        button.toolTip = model.headerDetailText
    }

    // MARK: - Presentation

    @objc private func toggleLegacy() {
        if isShown {
            hidePanel(animated: true)
        } else {
            showPanel()
        }
    }

    private func requestDismiss() {
        if #available(macOS 27.0, *) {
            if let session = statusItem.expandedInterfaceSession {
                session.cancel()
                return
            }
        }
        hidePanel(animated: true)
    }

    fileprivate func showPanel() {
        model.menuOpened()
        repositionPanel(animated: false)

        let reduceMotion = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        if !reduceMotion {
            panel.alphaValue = 0
        }
        panel.makeKeyAndOrderFront(nil)
        isShown = true

        if !reduceMotion {
            NSAnimationContext.runAnimationGroup { ctx in
                ctx.duration = 0.16
                ctx.timingFunction = CAMediaTimingFunction(name: .easeOut)
                panel.animator().alphaValue = 1
            }
        } else {
            panel.alphaValue = 1
        }

        installDismissMonitors()
    }

    fileprivate func hidePanel(animated: Bool) {
        removeDismissMonitors()
        guard isShown else { return }
        isShown = false

        let reduceMotion = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        if animated && !reduceMotion {
            NSAnimationContext.runAnimationGroup({ ctx in
                ctx.duration = 0.12
                ctx.timingFunction = CAMediaTimingFunction(name: .easeIn)
                panel.animator().alphaValue = 0
            }, completionHandler: { [weak self] in
                MainActor.assumeIsolated {
                    if self?.isShown == false {
                        self?.panel.orderOut(nil)
                        self?.panel.alphaValue = 1
                    }
                }
            })
        } else {
            panel.orderOut(nil)
            panel.alphaValue = 1
        }
    }

    private func repositionPanel(animated: Bool) {
        hostingView.layoutSubtreeIfNeeded()
        let size = hostingView.fittingSize
        let width = max(size.width, 296)
        let height = max(size.height, 120)

        guard let button = statusItem.button,
              let buttonWindow = button.window else {
            panel.setContentSize(NSSize(width: width, height: height))
            return
        }

        let buttonRectOnScreen = buttonWindow.convertToScreen(button.convert(button.bounds, to: nil))
        let screen = buttonWindow.screen ?? NSScreen.main
        let visible = screen?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)

        // Right-aligned under the status item (matching Apple Wi‑Fi / Bluetooth / Sound alignment),
        // clamped cleanly inside screen bounds with a 10pt breathing margin.
        var x = buttonRectOnScreen.maxX - width
        let minX = visible.minX + 10
        let maxX = visible.maxX - width - 10
        x = min(max(x, minX), maxX)

        let y = buttonRectOnScreen.minY - Self.menuBarGap - height
        let targetFrame = NSRect(x: round(x), y: round(y), width: ceil(width), height: ceil(height))
        panel.setFrame(targetFrame, display: true, animate: animated)
    }

    private func installDismissMonitors() {
        removeDismissMonitors()
        // Dismiss on click outside (macOS 14-26 fallback, and also catches desktop/app clicks cleanly on macOS 27)
        globalMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
            Task { @MainActor in
                guard let self, self.isShown else { return }
                let loc = NSEvent.mouseLocation
                if self.panel.frame.contains(loc) { return }
                if let b = self.statusItem.button, let bw = b.window {
                    let br = bw.convertToScreen(b.convert(b.bounds, to: nil))
                    if br.contains(loc) { return }
                }
                self.requestDismiss()
            }
        }
        localMonitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown]) { [weak self] event in
            if event.keyCode == 53 { // Escape
                self?.requestDismiss()
                return nil
            }
            return event
        }
    }

    private func removeDismissMonitors() {
        if let m = globalMonitor {
            NSEvent.removeMonitor(m)
            globalMonitor = nil
        }
        if let m = localMonitor {
            NSEvent.removeMonitor(m)
            localMonitor = nil
        }
    }

    // MARK: - Native Settings Window

    private func openSettingsWindow() {
        requestDismiss()
        if settingsWindow == nil {
            let hosting = NSHostingController(rootView: SettingsView(model: model))
            let w = NSWindow(contentViewController: hosting)
            w.title = L10n.pick(zh: "AgentLid 设置", en: "AgentLid Settings")
            w.styleMask = [.titled, .closable]
            w.isReleasedWhenClosed = false
            w.center()
            settingsWindow = w
        }
        NSApp.activate(ignoringOtherApps: true)
        settingsWindow?.makeKeyAndOrderFront(nil)
    }

    private func openGuideWindow() {
        requestDismiss()
        if guideWindow == nil {
            let view = ClosedDisplayGuideView(model: model) { [weak self] in
                self?.guideWindow?.orderOut(nil)
            }
            let hosting = NSHostingController(rootView: view)
            let w = NSWindow(contentViewController: hosting)
            w.title = L10n.pick(zh: "合盖运行配置", en: "Closed-Display Setup")
            w.styleMask = [.titled, .closable]
            w.isReleasedWhenClosed = false
            w.center()
            guideWindow = w
        }
        NSApp.activate(ignoringOtherApps: true)
        guideWindow?.makeKeyAndOrderFront(nil)
    }
}

@available(macOS 27.0, *)
extension StatusBarController: NSStatusItemExpandedInterfaceDelegate {
    nonisolated func statusItem(
        _ statusItem: NSStatusItem,
        didBegin expandedInterfaceSession: NSStatusItemExpandedInterfaceSession
    ) {
        MainActor.assumeIsolated {
            self.showPanel()
        }
    }

    nonisolated func statusItemDidEndExpandedInterfaceSession(
        _ statusItem: NSStatusItem,
        animated: Bool
    ) {
        MainActor.assumeIsolated {
            self.hidePanel(animated: animated)
        }
    }
}
