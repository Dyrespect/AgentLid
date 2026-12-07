import Foundation

/// App-Sandbox-safe IPC protocol between Mac App Store `AgentLid` and the companion `AgentLid Helper`.
///
/// Uses static notification names on `DistributedNotificationCenter` with `userInfo: nil`,
/// which macOS allows inside strict App Sandbox (`com.apple.security.app-sandbox = true`)
/// without requiring any temporary entitlements or custom Mach services.
public enum HelperBridgeProtocol {
    #if APP_STORE
    public static let helperGuideURL = URL(string: "https://pilipala.zj.cn/agentlid/")!
    #else
    public static let helperGuideURL = URL(string: "https://github.com/Dyrespect/AgentLid#closed-display-helper")!
    #endif

    /// App Store AgentLid -> AgentLid Helper
    public static let ping = Notification.Name("com.agentlid.bridge.ping")
    public static let enableSleepDisable = Notification.Name("com.agentlid.bridge.enable")
    public static let disableSleepDisable = Notification.Name("com.agentlid.bridge.disable")
    public static let heartbeat = Notification.Name("com.agentlid.bridge.heartbeat")
    public static let openSetup = Notification.Name("com.agentlid.bridge.openSetup")

    /// AgentLid Helper -> App Store AgentLid
    public static let statusReadyOff = Notification.Name("com.agentlid.bridge.status.ready.off")
    public static let statusReadyOn = Notification.Name("com.agentlid.bridge.status.ready.on")
    public static let statusNeedsAuth = Notification.Name("com.agentlid.bridge.status.needsAuth")
    public static let statusError = Notification.Name("com.agentlid.bridge.status.error")

    /// Heartbeat cadence sent by App Store AgentLid while closed-display mode is active.
    public static let heartbeatInterval: TimeInterval = 10

    /// Safety timeout: if Helper receives no heartbeat for this duration while `SleepDisabled == 1`,
    /// it automatically restores `pmset -a disablesleep 0` so the Mac is never left unable to sleep.
    public static let watchdogTimeout: TimeInterval = 35
}

public enum HelperConnectionState: Equatable, Sendable {
    case disconnected
    case needsSetup
    case connected(sleepDisabled: Bool)

    public var isReady: Bool {
        if case .connected = self { return true }
        return false
    }

    public var isSleepDisabled: Bool {
        if case .connected(let disabled) = self { return disabled }
        return false
    }
}

#if !APP_STORE
/// Shared pmset + narrow sudoers executor used by both the direct build of AgentLid
/// and the standalone AgentLid Helper companion app.
/// Excluded from Mac App Store builds so no privileged-command strings enter the sandboxed binary.
public enum PmsetExecutionResult: Equatable, Sendable {
    case success
    case cancelled
    case failed(String)
}

public enum PmsetExecutor {
    public static func isPasswordlessInstalled() -> Bool {
        FileManager.default.fileExists(atPath: SudoersRule.filePath)
    }

    public static func readSystemSleepDisabled() -> Bool? {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/pmset")
        process.arguments = ["-g"]
        let out = Pipe()
        process.standardOutput = out
        process.standardError = Pipe()
        do {
            try process.run()
            process.waitUntilExit()
            guard process.terminationStatus == 0 else { return nil }
            let data = out.fileHandleForReading.readDataToEndOfFile()
            guard let text = String(data: data, encoding: .utf8) else { return nil }
            return PmsetParser.parseSleepDisabled(text)
        } catch {
            return nil
        }
    }

    public static func runSudoNonInteractive(disableSleep: Bool) -> Bool {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/sudo")
        p.arguments = ["-n", "/usr/bin/pmset", "-a", "disablesleep", disableSleep ? "1" : "0"]
        p.standardOutput = Pipe()
        p.standardError = Pipe()
        do {
            try p.run()
            p.waitUntilExit()
            return p.terminationStatus == 0
        } catch {
            return false
        }
    }

    public static func runAppleScriptAdmin(_ shellCommand: String) -> PmsetExecutionResult {
        let escaped = shellCommand
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"")
        let script = "do shell script \"\(escaped)\" with administrator privileges"

        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
        p.arguments = ["-e", script]
        let errPipe = Pipe()
        p.standardOutput = Pipe()
        p.standardError = errPipe
        do {
            try p.run()
            p.waitUntilExit()
            if p.terminationStatus == 0 {
                return .success
            }
            let data = errPipe.fileHandleForReading.readDataToEndOfFile()
            let msg = (String(data: data, encoding: .utf8) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            if msg.contains("User canceled") || msg.contains("(-128)") || msg.contains("用户已取消") {
                return .cancelled
            }
            return .failed(msg.isEmpty ? "Exit code \(p.terminationStatus)" : msg)
        } catch {
            return .failed(error.localizedDescription)
        }
    }

    public static func installPasswordless(username: String) -> PmsetExecutionResult {
        guard let rule = SudoersRule.make(username: username) else {
            return .failed(L10n.pick(
                zh: "当前系统用户名格式不支持自动配置免密。",
                en: "Current macOS username is not supported for automatic sudoers setup."
            ))
        }
        let tmpPath = "/tmp/agentlid_sudoers_\(UUID().uuidString)"
        let tmpURL = URL(fileURLWithPath: tmpPath)
        do {
            try Data(rule.utf8).write(to: tmpURL, options: .atomic)
            try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: tmpPath)
        } catch {
            return .failed(error.localizedDescription)
        }

        let cmd = "/usr/sbin/chown root:wheel '\(tmpPath)' && /bin/chmod 0440 '\(tmpPath)' && /usr/sbin/visudo -cf '\(tmpPath)' && /bin/mv -f '\(tmpPath)' '\(SudoersRule.filePath)'"
        let result = runAppleScriptAdmin(cmd)
        try? FileManager.default.removeItem(atPath: tmpPath)
        return result
    }

    public static func removePasswordless() -> PmsetExecutionResult {
        runAppleScriptAdmin("/bin/rm -f '\(SudoersRule.filePath)'")
    }
}
#endif
