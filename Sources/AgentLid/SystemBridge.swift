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

#if !APP_STORE
// MARK: - pmset Control & Narrow Passwordless Rule (Direct / GitHub Edition)

final class PowerController: Sendable {
    static let shared = PowerController()

    func isPasswordlessInstalled() -> Bool {
        PmsetExecutor.isPasswordlessInstalled()
    }

    func readSystemSleepDisabled() -> Bool? {
        PmsetExecutor.readSystemSleepDisabled()
    }

    func setSleepDisabled(_ disable: Bool, completion: @escaping @Sendable (PowerChangeResult) -> Void) {
        let flag = disable ? "1" : "0"
        DispatchQueue.global(qos: .userInitiated).async {
            if PmsetExecutor.isPasswordlessInstalled() {
                if PmsetExecutor.runSudoNonInteractive(disableSleep: disable) {
                    completion(.success)
                    return
                }
            }
            let res = PmsetExecutor.runAppleScriptAdmin("/usr/bin/pmset -a disablesleep \(flag)")
            completion(Self.mapResult(res))
        }
    }

    func installPasswordless(username: String, completion: @escaping @Sendable (PowerChangeResult) -> Void) {
        DispatchQueue.global(qos: .userInitiated).async {
            completion(Self.mapResult(PmsetExecutor.installPasswordless(username: username)))
        }
    }

    func removePasswordless(completion: @escaping @Sendable (PowerChangeResult) -> Void) {
        DispatchQueue.global(qos: .userInitiated).async {
            completion(Self.mapResult(PmsetExecutor.removePasswordless()))
        }
    }

    private static func mapResult(_ r: PmsetExecutionResult) -> PowerChangeResult {
        switch r {
        case .success: return .success
        case .cancelled: return .cancelled
        case .failed(let msg): return .failed(msg)
        }
    }
}
#else
// MARK: - App-Sandbox-Safe Companion Helper Bridge (Mac App Store Edition)

@MainActor
final class HelperBridgeClient {
    var onStateChange: ((HelperConnectionState) -> Void)?

    private var observers: [NSObjectProtocol] = []
    private var heartbeatTimer: Timer?
    private var pingTimeoutWork: DispatchWorkItem?
    private var receivedReplyForPing = false

    func start() {
        guard observers.isEmpty else { return }
        let dnc = DistributedNotificationCenter.default()

        observers.append(dnc.addObserver(forName: HelperBridgeProtocol.statusReadyOff, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.markReply(.connected(sleepDisabled: false))
            }
        })
        observers.append(dnc.addObserver(forName: HelperBridgeProtocol.statusReadyOn, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.markReply(.connected(sleepDisabled: true))
            }
        })
        observers.append(dnc.addObserver(forName: HelperBridgeProtocol.statusNeedsAuth, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.markReply(.needsSetup)
            }
        })
        observers.append(dnc.addObserver(forName: HelperBridgeProtocol.statusError, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.markReply(.needsSetup)
            }
        })
    }

    func ping() {
        receivedReplyForPing = false
        pingTimeoutWork?.cancel()
        post(HelperBridgeProtocol.ping)

        let work = DispatchWorkItem { [weak self] in
            Task { @MainActor in
                guard let self, !self.receivedReplyForPing else { return }
                self.onStateChange?(.disconnected)
            }
        }
        pingTimeoutWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.2, execute: work)
    }

    func setSleepDisabled(_ disable: Bool) {
        post(disable ? HelperBridgeProtocol.enableSleepDisable : HelperBridgeProtocol.disableSleepDisable)
        setHeartbeatRunning(disable)
    }

    func openHelperSetup() {
        post(HelperBridgeProtocol.openSetup)
    }

    private func setHeartbeatRunning(_ running: Bool) {
        if running {
            guard heartbeatTimer == nil else { return }
            let timer = Timer(timeInterval: HelperBridgeProtocol.heartbeatInterval, repeats: true) { [weak self] _ in
                MainActor.assumeIsolated {
                    self?.post(HelperBridgeProtocol.heartbeat)
                }
            }
            RunLoop.main.add(timer, forMode: .common)
            heartbeatTimer = timer
        } else {
            heartbeatTimer?.invalidate()
            heartbeatTimer = nil
        }
    }

    private func markReply(_ state: HelperConnectionState) {
        receivedReplyForPing = true
        pingTimeoutWork?.cancel()
        pingTimeoutWork = nil
        onStateChange?(state)
    }

    private func post(_ name: Notification.Name) {
        DistributedNotificationCenter.default().postNotificationName(
            name,
            object: nil,
            userInfo: nil,
            deliverImmediately: true
        )
    }
}
#endif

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
