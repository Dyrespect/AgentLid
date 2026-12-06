import AgentLidCore
import AppKit
import SwiftUI

/// Native macOS 26/27 Control Center content hosted directly inside NSGlassEffectView.
/// Follows Apple HIG concentric geometry (24pt outer glass -> 10pt inset -> 14pt hover pills),
/// delicate glass hairlines, and 28x28 circular Control Center badges.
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

            // 2. Duration Section
            ControlSectionHeader(L10n.pick(zh: "保持时长", en: "Duration"))

            VStack(spacing: 2) {
                ForEach(SessionMode.presets, id: \.self) { mode in
                    ModeCircleRow(model: model, mode: mode, reduceMotion: reduceMotion)
                }
            }
            .padding(.horizontal, 8)
            .padding(.bottom, 8)

            GlassDivider()

            // 3. On-the-Go Controls (same circular badge grammar)
            VStack(spacing: 2) {
                NetworkKeepAliveRow(model: model, reduceMotion: reduceMotion)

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
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 8)

            GlassDivider()

            // 4. Concentric Bottom Footer Rows (matches "Wi‑Fi Settings…" / "Sound Settings…")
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

// MARK: - Control Center Primitives

private struct GlassDivider: View {
    var body: some View {
        Rectangle()
            .fill(Color.primary.opacity(0.10))
            .frame(height: 0.5)
            .padding(.horizontal, 16)
    }
}

private struct ControlSectionHeader: View {
    let title: String
    init(_ title: String) { self.title = title }

    var body: some View {
        Text(title)
            .font(.system(size: 11.5, weight: .semibold))
            .foregroundStyle(.secondary)
            .padding(.horizontal, 16)
            .padding(.top, 9)
            .padding(.bottom, 5)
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
    var checkmark: Bool = false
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

                if checkmark {
                    Image(systemName: "checkmark")
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(activeColor)
                } else if chevron {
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

private struct ModeCircleRow: View {
    @ObservedObject var model: AppModel
    let mode: SessionMode
    let reduceMotion: Bool

    private var isSelected: Bool { model.selectedMode == mode }
    private var isActiveRow: Bool { isSelected && model.effectiveActive }

    private var trailingText: String? {
        if isActiveRow {
            if case .minutes = mode, let rem = model.remainingSeconds {
                return DurationFormat.compact(rem)
            }
            return nil
        }
        if isSelected {
            return L10n.pick(zh: "默认", en: "Default")
        }
        let h = mode.hint()
        return h.isEmpty ? nil : h
    }

    var body: some View {
        ControlCircleRow(
            symbol: mode.symbol,
            active: isActiveRow,
            activeColor: .accentColor,
            title: mode.title(),
            trailing: trailingText,
            checkmark: isActiveRow,
            reduceMotion: reduceMotion
        ) {
            model.selectMode(mode)
        }
    }
}

private struct NetworkKeepAliveRow: View {
    @ObservedObject var model: AppModel
    let reduceMotion: Bool

    private var isActivelyKeepingAlive: Bool {
        model.effectiveActive && model.keepHotspotAlive
    }

    private var subtitleText: String {
        if !model.keepHotspotAlive {
            return L10n.pick(zh: "已关闭", en: "Off")
        }
        if isActivelyKeepingAlive {
            return model.network.connected
                ? L10n.pick(zh: "保活中 · 25 秒直连防空闲断网", en: "Active · 25s direct keep-alive")
                : L10n.pick(zh: "等待网络连入", en: "Waiting for connection")
        }
        return L10n.pick(zh: "防止热点 / 随身 Wi‑Fi 空闲断网", en: "Prevents idle Wi‑Fi & hotspot drops")
    }

    var body: some View {
        ControlCircleRow(
            symbol: "wifi",
            active: isActivelyKeepingAlive,
            activeColor: .green,
            title: L10n.pick(zh: "网络防断连", en: "Network Keep-Alive"),
            subtitle: subtitleText,
            trailing: model.keepHotspotAlive
                ? L10n.pick(zh: "开", en: "On")
                : L10n.pick(zh: "关", en: "Off"),
            reduceMotion: reduceMotion
        ) {
            model.setKeepHotspotAlive(!model.keepHotspotAlive)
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
