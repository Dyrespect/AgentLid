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

/// Non-linear duration stops for the Control Center capsule slider (15m .. 12h .. Forever)
public enum DurationOption: Equatable, Hashable, Sendable {
    case minutes(Int)
    case indefinite

    public static let sliderStops: [DurationOption] = [
        .minutes(15),
        .minutes(30),
        .minutes(45),
        .minutes(60),
        .minutes(90),
        .minutes(120),
        .minutes(180),
        .minutes(240),
        .minutes(360),
        .minutes(480),
        .minutes(720),
        .indefinite,
    ]

    public var sliderIndex: Int {
        Self.sliderStops.firstIndex(of: self) ?? (Self.sliderStops.count - 1)
    }

    public static func fromSliderIndex(_ index: Int) -> DurationOption {
        let clamped = min(max(index, 0), sliderStops.count - 1)
        return sliderStops[clamped]
    }

    public var rawKey: String {
        switch self {
        case .indefinite: return "indefinite"
        case .minutes(let m): return "m:\(m)"
        }
    }

    public static func from(rawKey: String) -> DurationOption {
        if rawKey.hasPrefix("m:"), let m = Int(rawKey.dropFirst(2)) {
            let candidate = DurationOption.minutes(m)
            if sliderStops.contains(candidate) {
                return candidate
            }
            // Snap legacy/custom minute value to nearest stop
            let timed = sliderStops.compactMap { opt -> Int? in
                if case .minutes(let v) = opt { return v }
                return nil
            }
            if let nearest = timed.min(by: { abs($0 - m) < abs($1 - m) }) {
                return .minutes(nearest)
            }
        }
        return .indefinite
    }

    public func title(lang: AppLanguage = L10n.current) -> String {
        switch self {
        case .indefinite:
            return L10n.pick(zh: "一直开启", en: "Forever", lang: lang)
        case .minutes(let m):
            if m < 60 {
                return L10n.pick(zh: "\(m) 分钟", en: "\(m) min", lang: lang)
            }
            let h = m / 60
            let rem = m % 60
            if lang == .zh {
                return rem == 0 ? "\(h) 小时" : "\(h) 小时 \(rem) 分"
            }
            if rem == 0 {
                return h == 1 ? "1 hour" : "\(h) hours"
            }
            return "\(h)h \(rem)m"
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

/// State machine for "Auto-Off on Lid Reopen"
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
