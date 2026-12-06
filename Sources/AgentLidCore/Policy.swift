import Foundation

/// App language (auto-detected from system locale, overridable for snapshots/tests)
public enum AppLanguage: String, Equatable, Sendable {
    case en
    case zh

    public static var systemDefault: AppLanguage {
        let preferred = Locale.preferredLanguages.first?.lowercased() ?? "en"
        return preferred.hasPrefix("zh") ? .zh : .en
    }
}

public enum L10n {
    nonisolated(unsafe) public static var overrideLanguage: AppLanguage?

    public static var current: AppLanguage {
        overrideLanguage ?? .systemDefault
    }

    public static func pick(zh: String, en: String) -> String {
        current == .zh ? zh : en
    }

    public static func pick(zh: String, en: String, lang: AppLanguage) -> String {
        lang == .zh ? zh : en
    }
}

/// Active sleep-prevention session mode
public enum SessionMode: Equatable, Hashable, Sendable {
    case indefinite
    case untilLidReopens
    case minutes(Int)

    public static let presets: [SessionMode] = [
        .indefinite,
        .untilLidReopens,
        .minutes(30),
        .minutes(60),
        .minutes(120),
    ]

    public var rawKey: String {
        switch self {
        case .indefinite: return "indefinite"
        case .untilLidReopens: return "lid"
        case .minutes(let m): return "m:\(m)"
        }
    }

    public static func from(rawKey: String) -> SessionMode {
        if rawKey == "lid" { return .untilLidReopens }
        if rawKey.hasPrefix("m:"), let m = Int(rawKey.dropFirst(2)), m > 0 {
            return .minutes(m)
        }
        return .indefinite
    }

    public func title(lang: AppLanguage = L10n.current) -> String {
        switch self {
        case .indefinite:
            return L10n.pick(zh: "一直开启", en: "Indefinitely", lang: lang)
        case .untilLidReopens:
            return L10n.pick(zh: "重新开盖为止", en: "Until Lid Reopens", lang: lang)
        case .minutes(let m):
            if m < 60 {
                return L10n.pick(zh: "\(m) 分钟", en: "\(m) Minutes", lang: lang)
            }
            let h = m / 60
            return L10n.pick(zh: "\(h) 小时", en: h == 1 ? "1 Hour" : "\(h) Hours", lang: lang)
        }
    }

    public func hint(lang: AppLanguage = L10n.current) -> String {
        switch self {
        case .indefinite:
            return L10n.pick(zh: "手动关", en: "Manual", lang: lang)
        case .untilLidReopens:
            return L10n.pick(zh: "掀开即恢复", en: "Auto-off", lang: lang)
        case .minutes:
            return ""
        }
    }

    public var symbol: String {
        switch self {
        case .indefinite: return "infinity"
        case .untilLidReopens: return "laptopcomputer"
        case .minutes: return "clock"
        }
    }
}

/// Pure battery auto-off policy (zero I/O, fully unit-tested)
public enum AutoOffAction: Equatable, Sendable {
    case none
    case suspend
    case resume
}

public enum AutoOffPolicy {
    public static let thresholds = [0, 10, 20, 30]

    public static func decide(
        intent: Bool,
        suspended: Bool,
        overridden: Bool = false,
        percent: Int,
        onAC: Bool,
        threshold: Int,
        hysteresis: Int = 5
    ) -> AutoOffAction {
        guard threshold > 0 else { return .none }

        if !suspended, intent, !onAC, !overridden, percent < threshold {
            return .suspend
        }
        if suspended, onAC, percent >= threshold + hysteresis {
            return .resume
        }
        return .none
    }

    public static func shouldKeepOverride(_ overridden: Bool, onAC: Bool) -> Bool {
        overridden && !onAC
    }
}

/// State machine for "Until Lid Reopens" sessions
public final class LidSessionTracker {
    private enum State {
        case inactive
        case waitingForClose
        case waitingForOpen
    }

    private var state: State = .inactive

    public init() {}

    public var isActive: Bool {
        if case .inactive = state { return false }
        return true
    }

    public var isWaitingForClose: Bool {
        if case .waitingForClose = state { return true }
        return false
    }

    public func start(lidClosed: Bool?) {
        state = (lidClosed == true) ? .waitingForOpen : .waitingForClose
    }

    public func cancel() {
        state = .inactive
    }

    /// Returns true once when a close -> reopen cycle completes.
    public func handle(lidClosed: Bool) -> Bool {
        switch (state, lidClosed) {
        case (.waitingForClose, true):
            state = .waitingForOpen
        case (.waitingForOpen, false):
            state = .inactive
            return true
        default:
            break
        }
        return false
    }
}

/// Single-source duration formatting for menu bar and popover
public enum DurationFormat {
    public static func compact(_ seconds: TimeInterval, lang: AppLanguage = L10n.current) -> String {
        let totalMinutes = max(1, Int((seconds / 60).rounded(.up)))
        if totalMinutes < 60 {
            return lang == .zh ? "\(totalMinutes)分" : "\(totalMinutes)m"
        }
        let h = totalMinutes / 60
        let m = totalMinutes % 60
        if lang == .zh {
            return m == 0 ? "\(h)小时" : "\(h)小时\(m)分"
        }
        return m == 0 ? "\(h)h" : "\(h)h \(m)m"
    }
}
