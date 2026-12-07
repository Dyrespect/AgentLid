import AgentLidCore
import AppKit
import SwiftUI

/// Native macOS 26/27 Control Center content hosted directly inside NSGlassEffectView.
/// Matches Apple's Sound / Display Control Center capsule slider + circular toggle rows.
struct MenuContent: View {
    @ObservedObject var model: AppModel
    var onOpenSettings: () -> Void = {}
    var onQuit: () -> Void = { NSApp.terminate(nil) }
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            // 1. Control Center Header (matches Wi‑Fi / Bluetooth top bar)
            HStack(alignment: .center, spacing: 10) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(L10n.pick(zh: "合盖运行", en: "AgentLid"))
                        .font(.system(size: 13.5, weight: .semibold))
                    Text(model.headerDetailText)
                        .font(.system(size: 11.5))
                        .foregroundStyle(model.suspendedForBattery ? Color.orange : .secondary)
                        .monospacedDigit()
                        .contentTransition(.numericText())
                        .lineLimit(1)
                }

                Spacer(minLength: 8)

                if model.busy {
                    ProgressView()
                        .controlSize(.small)
                        .frame(width: 38, height: 22)
                } else {
                    Toggle(
                        "AgentLid",
                        isOn: Binding(
                            get: { model.effectiveActive },
                            set: { model.toggle($0) }
                        )
                    )
                    .toggleStyle(.switch)
                    .labelsHidden()
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 14)
            .padding(.bottom, 11)

            GlassDivider()

            // 2. Apple Control Center Capsule Duration Slider (15m .. 12h .. Forever)
            DurationSliderSection(model: model, reduceMotion: reduceMotion)
                .padding(.horizontal, 16)
                .padding(.top, 10)
                .padding(.bottom, 11)

            GlassDivider()

            // 3. Symmetrical Circular Control Center Toggle Rows
            VStack(spacing: 2) {
                ReopenAutoOffRow(model: model, reduceMotion: reduceMotion)
                NetworkKeepAliveRow(model: model, reduceMotion: reduceMotion)

                #if APP_STORE
                if !model.helperState.isReady {
                    ControlCircleRow(
                        symbol: "laptopcomputer",
                        active: false,
                        activeColor: .orange,
                        title: L10n.pick(zh: "合盖模式扩展", en: "Closed-Display Mode"),
                        subtitle: model.helperState == .needsSetup
                            ? L10n.pick(zh: "已检测到助手 · 点击完成授权", en: "Helper found · Finish setup")
                            : L10n.pick(zh: "配好开源助手即可合盖运行", en: "Pair free helper for lid-closed mode"),
                        trailing: model.helperState == .needsSetup
                            ? L10n.pick(zh: "待授权", en: "Finish")
                            : L10n.pick(zh: "去配置", en: "Set Up"),
                        chevron: true,
                        reduceMotion: reduceMotion
                    ) {
                        model.openClosedDisplayGuide()
                    }
                }
                #else
                if !model.passwordlessReady {
                    ControlCircleRow(
                        symbol: "touchid",
                        active: false,
                        activeColor: .orange,
                        title: L10n.pick(zh: "开启免密一键切换", en: "One-Click Toggle"),
                        trailing: L10n.pick(zh: "授权一次", en: "Authorize"),
                        chevron: true,
                        reduceMotion: reduceMotion
                    ) {
                        model.setupPasswordless()
                    }
                }
                #endif
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 8)

            GlassDivider()

            // 4. Concentric Bottom Footer Rows
            VStack(spacing: 1) {
                ControlFooterRow(
                    title: L10n.pick(zh: "AgentLid 设置…", en: "AgentLid Settings…"),
                    trailing: model.threshold > 0
                        ? L10n.pick(zh: "低电 \(model.threshold)% 关", en: "Off < \(model.threshold)%")
                        : nil,
                    action: onOpenSettings
                )
                ControlFooterRow(
                    title: L10n.pick(zh: "退出 AgentLid", en: "Quit AgentLid"),
                    trailing: nil,
                    action: onQuit
                )
            }
            .padding(.horizontal, 8)
            .padding(.top, 6)
            .padding(.bottom, 9)
        }
        .frame(width: 296)
    }
}

// MARK: - Control Center Thick Capsule Slider (Sound / Brightness Style)

private struct DurationSliderSection: View {
    @ObservedObject var model: AppModel
    let reduceMotion: Bool

    @State private var dragIndex: Int?

    private var stops: [DurationOption] { DurationOption.sliderStops }
    private var activeIndex: Int { dragIndex ?? model.duration.sliderIndex }
    private var displayedOption: DurationOption { DurationOption.fromSliderIndex(activeIndex) }
    private var isDragging: Bool { dragIndex != nil }

    private var valueLabel: String {
        if isDragging {
            return displayedOption.title()
        }
        if model.effectiveActive, let rem = model.remainingSeconds {
            return L10n.pick(
                zh: "剩余 \(DurationFormat.compact(rem))",
                en: "\(DurationFormat.compact(rem)) left"
            )
        }
        return displayedOption.title()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack {
                Text(L10n.pick(zh: "保持时长", en: "Duration"))
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(.secondary)
                Spacer(minLength: 8)
                Text(valueLabel)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(isDragging || model.effectiveActive ? Color.accentColor : .secondary)
                    .monospacedDigit()
                    .contentTransition(.numericText())
            }

            CapsuleTrackSlider(
                index: activeIndex,
                count: stops.count,
                isActive: model.effectiveActive || isDragging,
                isIndefinite: displayedOption == .indefinite,
                isDragging: isDragging,
                reduceMotion: reduceMotion,
                onDragIndex: { nextIdx in
                    if dragIndex != nextIdx {
                        dragIndex = nextIdx
                        NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)
                    }
                },
                onCommitIndex: { finalIdx in
                    dragIndex = nil
                    model.commitDuration(DurationOption.fromSliderIndex(finalIdx))
                }
            )

            HStack {
                Text(L10n.pick(zh: "15分", en: "15m"))
                Spacer()
                Text(L10n.pick(zh: "2小时", en: "2h"))
                Spacer()
                Text(L10n.pick(zh: "一直开启", en: "Forever"))
            }
            .font(.system(size: 10))
            .foregroundStyle(.tertiary)
            .monospacedDigit()
            .padding(.horizontal, 2)
        }
    }
}

private struct CapsuleTrackSlider: View {
    let index: Int
    let count: Int
    let isActive: Bool
    let isIndefinite: Bool
    let isDragging: Bool
    let reduceMotion: Bool
    let onDragIndex: (Int) -> Void
    let onCommitIndex: (Int) -> Void

    private let trackHeight: CGFloat = 24
    private let thumbSize: CGFloat = 20

    var body: some View {
        GeometryReader { geo in
            let width = max(geo.size.width, trackHeight)
            let maxStep = max(count - 1, 1)
            let fraction = CGFloat(index) / CGFloat(maxStep)
            let usableTravel = max(width - trackHeight, 1)
            let thumbCenterX = (trackHeight / 2) + fraction * usableTravel
            let fillWidth = max(trackHeight, thumbCenterX + trackHeight / 2)

            ZStack(alignment: .leading) {
                // Recessed glass capsule track
                Capsule()
                    .fill(Color.primary.opacity(0.11))

                // Subtle magnetic stop dots on the unfilled portion
                HStack(spacing: 0) {
                    ForEach(0..<count, id: \.self) { stopIdx in
                        Circle()
                            .fill(Color.primary.opacity(stopIdx > index ? 0.16 : 0))
                            .frame(width: 2.5, height: 2.5)
                        if stopIdx < count - 1 {
                            Spacer(minLength: 0)
                        }
                    }
                }
                .padding(.horizontal, trackHeight / 2 - 1.25)

                // Active filled bar
                Capsule()
                    .fill(isActive ? AnyShapeStyle(Color.accentColor) : AnyShapeStyle(Color.primary.opacity(0.32)))
                    .frame(width: fillWidth, height: trackHeight)
                    .animation(isDragging || reduceMotion ? nil : .spring(response: 0.28, dampingFraction: 0.85), value: fillWidth)

                // Embedded leading symbol inside the filled bar (matching Apple Sound / Brightness sliders)
                if fraction >= 0.14 {
                    Image(systemName: isIndefinite ? "infinity" : "clock.fill")
                        .font(.system(size: 10.5, weight: .semibold))
                        .foregroundStyle(Color.white.opacity(0.92))
                        .frame(width: trackHeight, height: trackHeight)
                        .allowsHitTesting(false)
                }

                // Crisp white circular thumb
                Circle()
                    .fill(Color.white)
                    .frame(width: thumbSize, height: thumbSize)
                    .shadow(color: Color.black.opacity(0.22), radius: 2.5, x: 0, y: 1)
                    .scaleEffect(isDragging && !reduceMotion ? 1.07 : 1.0)
                    .offset(x: thumbCenterX - thumbSize / 2)
                    .animation(isDragging || reduceMotion ? nil : .spring(response: 0.26, dampingFraction: 0.84), value: thumbCenterX)

                // Hairline outer capsule rim
                Capsule()
                    .strokeBorder(Color.primary.opacity(0.10), lineWidth: 0.5)
            }
            .frame(height: trackHeight)
            .contentShape(Capsule())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { value in
                        let clampedX = min(max(value.location.x - trackHeight / 2, 0), usableTravel)
                        let ratio = clampedX / usableTravel
                        let mapped = Int((ratio * CGFloat(maxStep)).rounded())
                        onDragIndex(min(max(mapped, 0), maxStep))
                    }
                    .onEnded { value in
                        let clampedX = min(max(value.location.x - trackHeight / 2, 0), usableTravel)
                        let ratio = clampedX / usableTravel
                        let mapped = Int((ratio * CGFloat(maxStep)).rounded())
                        onCommitIndex(min(max(mapped, 0), maxStep))
                    }
            )
        }
        .frame(height: trackHeight)
    }
}

// MARK: - Control Center Primitives

private struct GlassDivider: View {
    var body: some View {
        Rectangle()
            .fill(Color.primary.opacity(0.10))
            .frame(height: 0.5)
            .padding(.horizontal, 16)
    }
}

private struct ControlCircleBadge: View {
    let symbol: String
    let active: Bool
    let activeColor: Color
    let reduceMotion: Bool

    var body: some View {
        ZStack {
            Circle()
                .fill(active ? AnyShapeStyle(activeColor) : AnyShapeStyle(Color.primary.opacity(0.10)))
            Image(systemName: symbol)
                .font(.system(size: 12.5, weight: .semibold))
                .foregroundStyle(active ? Color.white : Color.primary.opacity(0.88))
                .contentTransition(reduceMotion ? .identity : .symbolEffect(.replace))
        }
        .frame(width: 28, height: 28)
        .animation(reduceMotion ? nil : .spring(response: 0.28, dampingFraction: 0.82), value: active)
        .accessibilityHidden(true)
    }
}

private struct ControlRowButtonStyle: ButtonStyle {
    let reduceMotion: Bool

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(!reduceMotion && configuration.isPressed ? 0.985 : 1.0)
            .animation(reduceMotion ? nil : .spring(response: 0.22, dampingFraction: 0.8), value: configuration.isPressed)
    }
}

private struct ControlCircleRow: View {
    let symbol: String
    let active: Bool
    let activeColor: Color
    let title: String
    var subtitle: String? = nil
    var trailing: String? = nil
    var chevron: Bool = false
    let reduceMotion: Bool
    let action: () -> Void

    @State private var hover = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 10) {
                ControlCircleBadge(
                    symbol: symbol,
                    active: active,
                    activeColor: activeColor,
                    reduceMotion: reduceMotion
                )

                VStack(alignment: .leading, spacing: 1) {
                    Text(title)
                        .font(.system(size: 13, weight: active ? .medium : .regular))
                        .lineLimit(1)
                    if let subtitle {
                        Text(subtitle)
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                }

                Spacer(minLength: 8)

                if let trailing, !trailing.isEmpty {
                    Text(trailing)
                        .font(.system(size: 11.5))
                        .foregroundStyle(active ? activeColor : .secondary)
                        .monospacedDigit()
                        .contentTransition(.numericText())
                        .lineLimit(1)
                }

                if chevron {
                    Image(systemName: "chevron.right")
                        .font(.system(size: 10.5, weight: .semibold))
                        .foregroundStyle(.tertiary)
                }
            }
            .padding(.horizontal, 8)
            .frame(height: subtitle == nil ? 36 : 42)
            .contentShape(Rectangle())
            .background(
                hover ? Color.primary.opacity(0.08) : .clear,
                in: RoundedRectangle(cornerRadius: 14, style: .continuous)
            )
        }
        .buttonStyle(ControlRowButtonStyle(reduceMotion: reduceMotion))
        .onHover { hover = $0 }
    }
}

private struct ReopenAutoOffRow: View {
    @ObservedObject var model: AppModel
    let reduceMotion: Bool

    private var isLit: Bool { model.effectiveActive && model.autoOffOnReopen }

    private var subtitleText: String {
        if !model.autoOffOnReopen {
            return L10n.pick(zh: "已关闭 · 掀开盖子不自动停", en: "Off · Stays on when lid reopens")
        }
        if isLit {
            return model.lidClosed
                ? L10n.pick(zh: "合盖运行中 · 掀开即恢复休眠", en: "Lid closed · Turns off on open")
                : L10n.pick(zh: "合盖后再掀开屏幕即自动关闭", en: "Turns off when lid reopens")
        }
        return L10n.pick(zh: "合盖后再掀开屏幕自动恢复休眠", en: "Restores sleep when lid reopens")
    }

    var body: some View {
        ControlCircleRow(
            symbol: "laptopcomputer",
            active: isLit,
            activeColor: .accentColor,
            title: L10n.pick(zh: "重新开盖自动关", en: "Auto-Off on Reopen"),
            subtitle: subtitleText,
            trailing: model.autoOffOnReopen
                ? L10n.pick(zh: "开", en: "On")
                : L10n.pick(zh: "关", en: "Off"),
            reduceMotion: reduceMotion
        ) {
            model.setAutoOffOnReopen(!model.autoOffOnReopen)
        }
    }
}

private struct NetworkKeepAliveRow: View {
    @ObservedObject var model: AppModel
    let reduceMotion: Bool

    private var isLit: Bool { model.effectiveActive && model.keepNetworkAlive }

    private var subtitleText: String {
        if !model.keepNetworkAlive {
            return L10n.pick(zh: "已关闭", en: "Off")
        }
        if isLit {
            return model.network.connected
                ? L10n.pick(zh: "保活中 · 25 秒直连防空闲断网", en: "Active · 25s direct keep-alive")
                : L10n.pick(zh: "等待网络连入", en: "Waiting for connection")
        }
        return L10n.pick(zh: "防止热点 / 随身 Wi‑Fi 空闲断网", en: "Prevents idle Wi‑Fi & hotspot drops")
    }

    var body: some View {
        ControlCircleRow(
            symbol: "wifi",
            active: isLit,
            activeColor: .green,
            title: L10n.pick(zh: "网络防断连", en: "Network Keep-Alive"),
            subtitle: subtitleText,
            trailing: model.keepNetworkAlive
                ? L10n.pick(zh: "开", en: "On")
                : L10n.pick(zh: "关", en: "Off"),
            reduceMotion: reduceMotion
        ) {
            model.setKeepNetworkAlive(!model.keepNetworkAlive)
        }
        .help(L10n.pick(
            zh: "开启合盖运行期间每 25 秒发一次极轻量直连心跳，防止手机热点、随身 Wi‑Fi 或车载网络因空闲自动断开",
            en: "Sends a tiny direct ping every 25 seconds while active to prevent hotspots, pocket Wi‑Fi, or car Wi‑Fi from idling out"
        ))
    }
}

private struct ControlFooterRow: View {
    let title: String
    let trailing: String?
    let action: () -> Void
    @State private var hover = false

    var body: some View {
        Button(action: action) {
            HStack {
                Text(title)
                    .font(.system(size: 13))
                Spacer(minLength: 8)
                if let trailing {
                    Text(trailing)
                        .font(.system(size: 11.5))
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                }
            }
            .padding(.horizontal, 8)
            .frame(height: 30)
            .contentShape(Rectangle())
            .background(
                hover ? Color.primary.opacity(0.08) : .clear,
                in: RoundedRectangle(cornerRadius: 12, style: .continuous)
            )
        }
        .buttonStyle(.plain)
        .onHover { hover = $0 }
    }
}
