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

// 5. Bilingual mode & duration formatting
for m in SessionMode.presets {
    expect(SessionMode.from(rawKey: m.rawKey), m, "round-trip \(m.rawKey)")
    expect(m.title(lang: .en).isEmpty, false, "EN title non-empty \(m.rawKey)")
    expect(m.title(lang: .zh).isEmpty, false, "ZH title non-empty \(m.rawKey)")
}
expect(DurationFormat.compact(42 * 60, lang: .en), "42m", "EN compact minutes")
expect(DurationFormat.compact(90 * 60, lang: .en), "1h 30m", "EN compact hours+minutes")
expect(DurationFormat.compact(42 * 60, lang: .zh), "42分", "ZH compact minutes")
expect(DurationFormat.compact(90 * 60, lang: .zh), "1小时30分", "ZH compact hours+minutes")

// 6. SF Symbols verification
let symbols = [
    "laptopcomputer",
    "bolt.horizontal.circle.fill",
    "battery.25percent",
    "infinity",
    "clock",
    "personalhotspot",
    "touchid",
    "checkmark",
    "checkmark.circle.fill",
    "chevron.right",
]
for sym in symbols {
    expect(NSImage(systemSymbolName: sym, accessibilityDescription: nil) != nil, true, "SF Symbol exists: \(sym)")
}

// 7. Native UI guard: forbid hardcoded RGB/Hex colors in UI sources
let root = URL(fileURLWithPath: #filePath)
    .deletingLastPathComponent()
    .deletingLastPathComponent()
    .appendingPathComponent("AgentLid")
if let files = try? FileManager.default.contentsOfDirectory(at: root, includingPropertiesForKeys: nil) {
    let forbidden = ["Color(red:", "NSColor(red:", "Color(hex:", "#FF", "UIColor("]
    for f in files where f.pathExtension == "swift" {
        let content = (try? String(contentsOf: f, encoding: .utf8)) ?? ""
        for pat in forbidden {
            expect(content.contains(pat), false, "\(f.lastPathComponent) forbids \(pat)")
        }
    }
}

if failures > 0 {
    print("FAILED: \(failures) check(s)")
    exit(1)
}
print("ALL CHECKS PASSED")
