import AppKit

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    let model = AppModel(snapshot: Snapshot.active)
    private var statusBarController: StatusBarController?

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
        if Snapshot.active {
            Snapshot.run()
            return
        }
        model.start()
        statusBarController = StatusBarController(model: model)
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard !Snapshot.active else { return .terminateNow }
        model.terminateCleanly {
            NSApp.reply(toApplicationShouldTerminate: true)
        }
        return .terminateLater
    }
}

let args = CommandLine.arguments
if let i = args.firstIndex(of: "--snapshot"), i + 1 < args.count {
    Snapshot.dir = URL(fileURLWithPath: args[i + 1])
}

MainActor.assumeIsolated {
    let app = NSApplication.shared
    let delegate = AppDelegate()
    app.delegate = delegate
    app.run()
}
