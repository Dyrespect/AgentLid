import AgentLidCore
import Foundation
import IOKit
import IOKit.ps
import IOKit.pwr_mgt
import Network

public enum PowerChangeResult: Sendable {
    case success
    case cancelled
    case failed(String)
}

// MARK: - pmset Control & Narrow Passwordless Rule

final class PowerController: Sendable {
    static let shared = PowerController()

    func isPasswordlessInstalled() -> Bool {
        FileManager.default.fileExists(atPath: SudoersRule.filePath)
    }

    func readSystemSleepDisabled() -> Bool? {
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

    func setSleepDisabled(_ disable: Bool, completion: @escaping @Sendable (PowerChangeResult) -> Void) {
        let flag = disable ? "1" : "0"
        DispatchQueue.global(qos: .userInitiated).async {
            if self.isPasswordlessInstalled() {
                if self.runSudoNonInteractive(flag: flag) {
                    completion(.success)
                    return
                }
            }
            completion(self.runAppleScriptAdmin("/usr/bin/pmset -a disablesleep \(flag)"))
        }
    }

    func installPasswordless(username: String, completion: @escaping @Sendable (PowerChangeResult) -> Void) {
        guard let rule = SudoersRule.make(username: username) else {
            completion(.failed(L10n.pick(
                zh: "当前系统用户名格式不支持自动配置免密。",
                en: "Current macOS username is not supported for automatic sudoers setup."
            )))
            return
        }
        DispatchQueue.global(qos: .userInitiated).async {
            let tmpPath = "/tmp/agentlid_sudoers_\(UUID().uuidString)"
            let tmpURL = URL(fileURLWithPath: tmpPath)
            do {
                try Data(rule.utf8).write(to: tmpURL, options: .atomic)
                try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: tmpPath)
            } catch {
                completion(.failed(error.localizedDescription))
                return
            }

            let cmd = "/usr/sbin/chown root:wheel '\(tmpPath)' && /bin/chmod 0440 '\(tmpPath)' && /usr/sbin/visudo -cf '\(tmpPath)' && /bin/mv -f '\(tmpPath)' '\(SudoersRule.filePath)'"
            let result = self.runAppleScriptAdmin(cmd)
            try? FileManager.default.removeItem(atPath: tmpPath)
            completion(result)
        }
    }

    func removePasswordless(completion: @escaping @Sendable (PowerChangeResult) -> Void) {
        DispatchQueue.global(qos: .userInitiated).async {
            let result = self.runAppleScriptAdmin("/bin/rm -f '\(SudoersRule.filePath)'")
            completion(result)
        }
    }

    private func runSudoNonInteractive(flag: String) -> Bool {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/sudo")
        p.arguments = ["-n", "/usr/bin/pmset", "-a", "disablesleep", flag]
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

    private func runAppleScriptAdmin(_ shellCommand: String) -> PowerChangeResult {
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
}

// MARK: - Prevent Idle System/Network Sleep (Allows Display to Turn Off for Battery Efficiency)

@MainActor
final class SystemWakeKeeper {
    private var assertionID: IOPMAssertionID = 0
    private var activity: NSObjectProtocol?

    func prevent() {
        if assertionID == 0 {
            let res = IOPMAssertionCreateWithName(
                kIOPMAssertPreventUserIdleSystemSleep as CFString,
                IOPMAssertionLevel(kIOPMAssertionLevelOn),
                "AgentLid: keeping CPU and network active for background agents" as CFString,
                &assertionID
            )
            if res != kIOReturnSuccess {
                assertionID = 0
            }
        }
        if activity == nil {
            activity = ProcessInfo.processInfo.beginActivity(
                options: [.idleSystemSleepDisabled],
                reason: "AgentLid active"
            )
        }
    }

    func allow() {
        if assertionID != 0 {
            IOPMAssertionRelease(assertionID)
            assertionID = 0
        }
        if let activity {
            ProcessInfo.processInfo.endActivity(activity)
            self.activity = nil
        }
    }
}

// MARK: - iPhone Personal Hotspot Keep-Alive (Direct 25s Lightweight HEAD Ping)

@MainActor
final class HotspotKeeper {
    private var timer: Timer?
    private let session: URLSession = {
        let cfg = URLSessionConfiguration.ephemeral
        cfg.connectionProxyDictionary = [:]
        cfg.timeoutIntervalForRequest = 8
        cfg.timeoutIntervalForResource = 8
        cfg.requestCachePolicy = .reloadIgnoringLocalAndRemoteCacheData
        cfg.waitsForConnectivity = false
        return URLSession(configuration: cfg)
    }()

    private static let probeURL = URL(string: "http://captive.apple.com/hotspot-detect.html")!

    func setRunning(_ shouldRun: Bool) {
        if shouldRun {
            guard timer == nil else { return }
            ping()
            let t = Timer(timeInterval: 25, repeats: true) { [weak self] _ in
                Task { @MainActor in self?.ping() }
            }
            RunLoop.main.add(t, forMode: .common)
            timer = t
        } else {
            timer?.invalidate()
            timer = nil
        }
    }

    private func ping() {
        var req = URLRequest(url: Self.probeURL)
        req.httpMethod = "HEAD"
        session.dataTask(with: req) { _, _, _ in }.resume()
    }
}

// MARK: - Battery Monitor (IOKit Event-Driven)

struct BatterySnapshot: Equatable {
    let percent: Int
    let onAC: Bool
    let charging: Bool
}

@MainActor
final class BatteryMonitor {
    var onChange: ((BatterySnapshot) -> Void)?
    private var runLoopSource: CFRunLoopSource?

    func start() {
        guard runLoopSource == nil else { return }
        let context = Unmanaged.passUnretained(self).toOpaque()
        guard let source = IOPSNotificationCreateRunLoopSource({ ctx in
            guard let ctx else { return }
            let monitor = Unmanaged<BatteryMonitor>.fromOpaque(ctx).takeUnretainedValue()
            MainActor.assumeIsolated { monitor.emit() }
        }, context)?.takeRetainedValue() else { return }

        runLoopSource = source
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .defaultMode)
        emit()
    }

    func currentSnapshot() -> BatterySnapshot? {
        let blob = IOPSCopyPowerSourcesInfo().takeRetainedValue()
        let sources = IOPSCopyPowerSourcesList(blob).takeRetainedValue() as [CFTypeRef]
        for source in sources {
            guard let desc = IOPSGetPowerSourceDescription(blob, source)?
                .takeUnretainedValue() as? [String: Any],
                  let type = desc[kIOPSTypeKey] as? String,
                  type == kIOPSInternalBatteryType,
                  let current = desc[kIOPSCurrentCapacityKey] as? Int,
                  let maximum = desc[kIOPSMaxCapacityKey] as? Int,
                  maximum > 0 else { continue }

            let state = desc[kIOPSPowerSourceStateKey] as? String
            let onAC = (state == kIOPSACPowerValue)
            let charging = (desc[kIOPSIsChargingKey] as? Bool) ?? false
            let pct = Int((Double(current) / Double(maximum)) * 100.0)
            return BatterySnapshot(percent: pct, onAC: onAC, charging: charging)
        }
        return nil
    }

    private func emit() {
        if let snap = currentSnapshot() {
            onChange?(snap)
        }
    }
}

// MARK: - Lid Clamshell Monitor (IOKit IOPMrootDomain Event-Driven)

private let clamshellStateChangeMessage = (UInt32(0x38) << 26) | (UInt32(13) << 14) | UInt32(0x100)
private let clamshellStateBit = UInt(1 << 0)

@MainActor
final class LidMonitor {
    var onChange: ((Bool) -> Void)?
    private(set) var isClosed: Bool?

    private var rootDomain: io_service_t = IO_OBJECT_NULL
    private var notificationPort: IONotificationPortRef?
    private var notifier: io_object_t = IO_OBJECT_NULL

    @discardableResult
    func start() -> Bool {
        guard notificationPort == nil else { return true }
        let service = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("IOPMrootDomain"))
        guard service != IO_OBJECT_NULL else { return false }
        guard let port = IONotificationPortCreate(kIOMainPortDefault) else {
            IOObjectRelease(service)
            return false
        }

        rootDomain = service
        notificationPort = port
        IONotificationPortSetDispatchQueue(port, .main)

        let context = Unmanaged.passUnretained(self).toOpaque()
        let result = IOServiceAddInterestNotification(
            port,
            service,
            kIOGeneralInterest,
            { context, _, messageType, messageArgument in
                guard messageType == clamshellStateChangeMessage, let context else { return }
                let closed = (UInt(bitPattern: messageArgument) & clamshellStateBit) != 0
                MainActor.assumeIsolated {
                    let monitor = Unmanaged<LidMonitor>.fromOpaque(context).takeUnretainedValue()
                    monitor.emit(closed: closed)
                }
            },
            context,
            &notifier
        )

        guard result == kIOReturnSuccess else {
            stop()
            return false
        }

        if let closed = readClamshellState() {
            emit(closed: closed)
        }
        return true
    }

    func stop() {
        if notifier != IO_OBJECT_NULL {
            IOObjectRelease(notifier)
            notifier = IO_OBJECT_NULL
        }
        if let port = notificationPort {
            IONotificationPortDestroy(port)
            notificationPort = nil
        }
        if rootDomain != IO_OBJECT_NULL {
            IOObjectRelease(rootDomain)
            rootDomain = IO_OBJECT_NULL
        }
        isClosed = nil
    }

    private func emit(closed: Bool) {
        guard closed != isClosed else { return }
        isClosed = closed
        onChange?(closed)
    }

    private func readClamshellState() -> Bool? {
        guard rootDomain != IO_OBJECT_NULL,
              let prop = IORegistryEntryCreateCFProperty(
                  rootDomain,
                  kAppleClamshellStateKey as CFString,
                  kCFAllocatorDefault,
                  0
              )?.takeRetainedValue() as? NSNumber else { return nil }
        return prop.boolValue
    }
}

// MARK: - Network Connectivity Monitor

struct NetworkSnapshot: Equatable {
    let connected: Bool
    let wifi: Bool
}

@MainActor
final class NetworkMonitor {
    var onChange: ((NetworkSnapshot) -> Void)?
    private let monitor = NWPathMonitor()
    private let queue = DispatchQueue(label: "com.agentlid.app.net")

    func start() {
        monitor.pathUpdateHandler = { [weak self] path in
            let snap = NetworkSnapshot(
                connected: path.status == .satisfied,
                wifi: path.usesInterfaceType(.wifi)
            )
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    self?.onChange?(snap)
                }
            }
        }
        monitor.start(queue: queue)
    }
}
