import AgentLidCore
import AppKit
import Foundation

var failures = 0

func expect<T: Equatable>(_ actual: T, _ expected: T, _ label: String) {
    if actual != expected {
        failures += 1
        print("FAIL — \(label): got \(actual), expected \(expected)")
    } else {
        print("ok   — \(label)")
    }
}

// 1. Battery auto-off & AC hysteresis policy
expect(AutoOffPolicy.decide(intent: true, suspended: false, percent: 5, onAC: false, threshold: 0), .none, "threshold 0 disables")
expect(AutoOffPolicy.decide(intent: true, suspended: false, percent: 19, onAC: false, threshold: 20), .suspend, "suspend below floor on battery")
expect(AutoOffPolicy.decide(intent: true, suspended: false, percent: 20, onAC: false, threshold: 20), .none, "no suspend at exact floor")
expect(AutoOffPolicy.decide(intent: true, suspended: false, percent: 10, onAC: true, threshold: 20), .none, "no suspend on AC")
expect(AutoOffPolicy.decide(intent: true, suspended: true, percent: 25, onAC: true, threshold: 20), .resume, "resume on AC past hysteresis")
expect(AutoOffPolicy.decide(intent: true, suspended: true, percent: 24, onAC: true, threshold: 20), .none, "no resume below hysteresis")
expect(AutoOffPolicy.decide(intent: true, suspended: false, overridden: true, percent: 8, onAC: false, threshold: 20), .none, "override suppresses suspend")
expect(AutoOffPolicy.shouldKeepOverride(true, onAC: true), false, "AC clears manual override")

// 2. Lid close/reopen tracker
let tracker = LidSessionTracker()
tracker.start(lidClosed: false)
expect(tracker.isWaitingForClose, true, "open-start waits for close")
expect(tracker.handle(lidClosed: false), false, "still open does not expire")
expect(tracker.handle(lidClosed: true), false, "close arms reopen trigger")
expect(tracker.handle(lidClosed: false), true, "reopen expires session")
expect(tracker.handle(lidClosed: false), false, "expires only once")

// 3. pmset -g parser
expect(PmsetParser.parseSleepDisabled("System-wide power settings:\n SleepDisabled\t\t0\n"), false, "parse SleepDisabled 0")
expect(PmsetParser.parseSleepDisabled("System-wide power settings:\n SleepDisabled        1\n"), true, "parse SleepDisabled 1")

// 4. Sudoers rule generation & injection guard
expect(SudoersRule.isValidUsername("alice"), true, "valid username")
expect(SudoersRule.isValidUsername("bad user"), false, "rejects spaces")
expect(SudoersRule.isValidUsername("alice\nALL=(ALL) ALL"), false, "rejects newline injection")
expect(SudoersRule.make(username: "alice")?.contains("NOPASSWD: /usr/bin/pmset -a disablesleep 0, /usr/bin/pmset -a disablesleep 1"), true, "narrow pmset-only rule")

// 5. 12-stop capsule slider duration model & bilingual formatting
expect(DurationOption.sliderStops.count, 12, "12 slider stops")
expect(DurationOption.sliderStops.last, .indefinite, "rightmost stop is Forever")
for (idx, stop) in DurationOption.sliderStops.enumerated() {
    expect(stop.sliderIndex, idx, "sliderIndex \(stop.rawKey)")
    expect(DurationOption.fromSliderIndex(idx), stop, "fromSliderIndex \(idx)")
    expect(DurationOption.from(rawKey: stop.rawKey), stop, "round-trip \(stop.rawKey)")
    expect(stop.title(lang: .en).isEmpty, false, "EN title \(stop.rawKey)")
    expect(stop.title(lang: .zh).isEmpty, false, "ZH title \(stop.rawKey)")
}
expect(DurationFormat.compact(42 * 60, lang: .en), "42m", "EN compact minutes")
expect(DurationFormat.compact(165 * 60, lang: .en), "2h 45m", "EN compact hours+minutes")
expect(DurationFormat.compact(42 * 60, lang: .zh), "42分", "ZH compact minutes")
expect(DurationFormat.compact(165 * 60, lang: .zh), "2小时45分", "ZH compact hours+minutes")

// 6. Helper bridge protocol & state machine
expect(HelperBridgeProtocol.watchdogTimeout > HelperBridgeProtocol.heartbeatInterval * 2, true, "watchdog exceeds 2x heartbeat")
expect(HelperBridgeProtocol.helperGuideURL.scheme, "https", "helper guide URL uses https")
expect(HelperConnectionState.disconnected.isReady, false, "disconnected not ready")
expect(HelperConnectionState.needsSetup.isReady, false, "needsSetup not ready")
expect(HelperConnectionState.connected(sleepDisabled: false).isReady, true, "connected(false) is ready")
expect(HelperConnectionState.connected(sleepDisabled: false).isSleepDisabled, false, "connected(false) sleepDisabled")
expect(HelperConnectionState.connected(sleepDisabled: true).isSleepDisabled, true, "connected(true) sleepDisabled")

// 7. SF Symbols verification
let symbols = [
    "laptopcomputer",
    "bolt.horizontal.circle.fill",
    "battery.25percent",
    "infinity",
    "clock.fill",
    "wifi",
    "touchid",
    "checkmark.circle.fill",
    "exclamationmark.circle.fill",
    "circle",
    "chevron.right",
]
for sym in symbols {
    expect(NSImage(systemSymbolName: sym, accessibilityDescription: nil) != nil, true, "SF Symbol exists: \(sym)")
}

// 8. Native UI guard: forbid hardcoded RGB/Hex colors in UI sources (AgentLid + AgentLidHelper)
let sourcesRoot = URL(fileURLWithPath: #filePath)
    .deletingLastPathComponent()
    .deletingLastPathComponent()
for dirName in ["AgentLid", "AgentLidHelper"] {
    let dir = sourcesRoot.appendingPathComponent(dirName)
    if let files = try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil) {
        let forbidden = ["Color(red:", "NSColor(red:", "Color(hex:", "#FF", "UIColor("]
        for f in files where f.pathExtension == "swift" {
            let content = (try? String(contentsOf: f, encoding: .utf8)) ?? ""
            for pat in forbidden {
                expect(content.contains(pat), false, "\(dirName)/\(f.lastPathComponent) forbids \(pat)")
            }
        }
    }
}

if failures > 0 {
    print("FAILED: \(failures) check(s)")
    exit(1)
}
print("ALL CHECKS PASSED")
