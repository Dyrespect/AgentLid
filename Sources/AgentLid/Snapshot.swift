import AgentLidCore
import AppKit
import SwiftUI

/// Renders bilingual (English + Chinese) Light & Dark PNG snapshots for README and visual QA.
@MainActor
enum Snapshot {
    nonisolated(unsafe) static var dir: URL?
    nonisolated static var active: Bool { dir != nil }

    static func run() {
        guard let dir else { return }
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)

        Task { @MainActor in
            for lang in [AppLanguage.en, .zh] {
                L10n.overrideLanguage = lang
                for (theme, appearance) in [("light", NSAppearance.Name.aqua), ("dark", .darkAqua)] {
                    NSApp.appearance = NSAppearance(named: appearance)

                    let activeModel = AppModel(snapshot: true)
                    activeModel.intent = true
                    activeModel.duration = .minutes(180)
                    activeModel.remainingSeconds = 165 * 60
                    activeModel.autoOffOnReopen = true
                    activeModel.keepNetworkAlive = true
                    activeModel.threshold = 20
                    activeModel.passwordlessReady = true
                    activeModel.battery = BatterySnapshot(percent: 84, onAC: false, charging: false)
                    activeModel.network = NetworkSnapshot(connected: true, wifi: true)
                    await render(menuCard(MenuContent(model: activeModel)), "\(lang.rawValue)-active-\(theme)")

                    await render(
                        SettingsView(model: activeModel)
                            .background(Color(nsColor: .windowBackgroundColor)),
                        "\(lang.rawValue)-settings-\(theme)"
                    )

                    #if APP_STORE
                    let guideModel = AppModel(snapshot: true)
                    guideModel.helperState = .disconnected
                    await render(
                        ClosedDisplayGuideView(model: guideModel)
                            .background(Color(nsColor: .windowBackgroundColor)),
                        "\(lang.rawValue)-guide-\(theme)"
                    )
                    #endif
                }
            }
            print("Snapshots saved to: \(dir.path)")
            exit(0)
        }
    }

    private static func menuCard<V: View>(_ v: V) -> some View {
        v.background(Color(nsColor: .windowBackgroundColor), in: RoundedRectangle(cornerRadius: 24, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 24, style: .continuous).strokeBorder(Color.primary.opacity(0.14), lineWidth: 0.75))
            .padding(14)
    }

    private static func render<V: View>(_ view: V, _ name: String) async {
        let host = NSHostingView(rootView: view)
        host.frame = NSRect(origin: .zero, size: host.fittingSize)
        let w = NSWindow(contentRect: host.frame, styleMask: [.borderless], backing: .buffered, defer: false)
        w.isOpaque = false
        w.backgroundColor = .clear
        w.contentView = host
        w.alphaValue = 0
        w.orderFront(nil)
        try? await Task.sleep(for: .milliseconds(300))
        host.frame = NSRect(origin: .zero, size: host.fittingSize)
        w.setContentSize(host.frame.size)
        try? await Task.sleep(for: .milliseconds(150))
        save(host, name)
        w.orderOut(nil)
    }

    private static func save(_ v: NSView, _ name: String) {
        v.layoutSubtreeIfNeeded()
        guard let dir, let rep = v.bitmapImageRepForCachingDisplay(in: v.bounds) else { return }
        v.cacheDisplay(in: v.bounds, to: rep)
        if let png = rep.representation(using: .png, properties: [:]) {
            try? png.write(to: dir.appendingPathComponent("\(name).png"))
        }
    }
}
