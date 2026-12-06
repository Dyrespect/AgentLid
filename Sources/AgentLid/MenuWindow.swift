import AgentLidCore
import AppKit
import SwiftUI

struct MenuLabel: View {
    @ObservedObject var model: AppModel

    var body: some View {
        let text = model.menuBarText
        if text.isEmpty {
            Image(systemName: model.menuBarSymbol)
        } else {
            Label {
                Text(text).monospacedDigit()
            } icon: {
                Image(systemName: model.menuBarSymbol)
            }
            .labelStyle(.titleAndIcon)
        }
    }
}

/// Native macOS Control Center popover (MenuBarExtra .window, macOS 26+ Liquid Glass).
/// Zero custom backgrounds or RGB hex values; unified 26x26 circular badge grammar.
struct MenuContent: View {
    @ObservedObject var model: AppModel
    @Environment(\.openSettings) private var openSettings
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            // 1. Control Center Header
            HStack(alignment: .center, spacing: 10) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(L10n.pick(zh: "合盖运行", en: "AgentLid"))
                        .font(.headline)
                    Text(model.headerDetailText)
                        .font(.caption)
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
            .padding(.horizontal, 14)
            .padding(.top, 12)
            .padding(.bottom, 10)

            ControlDivider()

            // 2. Duration Presets
            ControlSectionHeader(L10n.pick(zh: "保持时长", en: "Duration"))

            VStack(spacing: 1) {
                ForEach(SessionMode.presets, id: \.self) { mode in
                    ModeCircleRow(model: model, mode: mode, reduceMotion: reduceMotion)
                }
            }
            .padding(.horizontal, 6)
            .padding(.bottom, 6)

            ControlDivider()

            // 3. On-the-Go Controls
            VStack(spacing: 1) {
                HotspotCircleRow(model: model, reduceMotion: reduceMotion)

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
            .padding(.horizontal, 6)
            .padding(.vertical, 6)

            ControlDivider()

            // 4. Native Footer Rows
            VStack(spacing: 1) {
                ControlFooterRow(
                    title: L10n.pick(zh: "AgentLid 设置…", en: "AgentLid Settings…"),
                    trailing: model.threshold > 0
                        ? L10n.pick(zh: "低电 \(model.threshold)% 关", en: "Off < \(model.threshold)%")
                        : nil
                ) {
                    NSApp.activate()
                    openSettings()
                }
                ControlFooterRow(
                    title: L10n.pick(zh: "退出 AgentLid", en: "Quit AgentLid"),
                    trailing: nil
                ) {
                    NSApp.terminate(nil)
                }
            }
            .padding(.horizontal, 6)
            .padding(.top, 4)
            .padding(.bottom, 6)
        }
        .frame(width: 288)
        .onAppear { model.menuOpened() }
    }
}

// MARK: - Control Center Primitives

private struct ControlDivider: View {
    var body: some View {
        Divider()
            .padding(.horizontal, 14)
    }
}

private struct ControlSectionHeader: View {
    let title: String
    init(_ title: String) { self.title = title }

    var body: some View {
        Text(title)
            .font(.caption.weight(.semibold))
            .foregroundStyle(.secondary)
            .padding(.horizontal, 14)
            .padding(.top, 8)
            .padding(.bottom, 4)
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
                .fill(active ? AnyShapeStyle(activeColor) : AnyShapeStyle(Color.primary.opacity(0.09)))
            Image(systemName: symbol)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(active ? Color.white : Color.primary.opacity(0.85))
                .contentTransition(reduceMotion ? .identity : .symbolEffect(.replace))
        }
        .frame(width: 26, height: 26)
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
                        .font(.body.weight(active ? .medium : .regular))
                        .lineLimit(1)
                    if let subtitle {
                        Text(subtitle)
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                }

                Spacer(minLength: 8)

                if let trailing, !trailing.isEmpty {
                    Text(trailing)
                        .font(.caption)
                        .foregroundStyle(active ? activeColor : .secondary)
                        .monospacedDigit()
                        .contentTransition(.numericText())
                        .lineLimit(1)
                }

                if checkmark {
                    Image(systemName: "checkmark")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(activeColor)
                } else if chevron {
                    Image(systemName: "chevron.right")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(.tertiary)
                }
            }
            .padding(.horizontal, 8)
            .frame(height: subtitle == nil ? 34 : 38)
            .contentShape(Rectangle())
            .background(
                hover ? Color.primary.opacity(0.08) : .clear,
                in: RoundedRectangle(cornerRadius: 8, style: .continuous)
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

private struct HotspotCircleRow: View {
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
                ? L10n.pick(zh: "保活中 · 25 秒直连防热点断网", en: "Active · 25s direct keep-alive")
                : L10n.pick(zh: "等待网络连入", en: "Waiting for connection")
        }
        return L10n.pick(zh: "开启合盖运行时自动保活", en: "Keeps iPhone Hotspot alive")
    }

    var body: some View {
        ControlCircleRow(
            symbol: "personalhotspot",
            active: isActivelyKeepingAlive,
            activeColor: .green,
            title: L10n.pick(zh: "手机热点防断连", en: "Hotspot Keep-Alive"),
            subtitle: subtitleText,
            trailing: model.keepHotspotAlive
                ? L10n.pick(zh: "开", en: "On")
                : L10n.pick(zh: "关", en: "Off"),
            reduceMotion: reduceMotion
        ) {
            model.setKeepHotspotAlive(!model.keepHotspotAlive)
        }
        .help(L10n.pick(
            zh: "开启合盖运行期间每 25 秒发一次极轻量直连心跳，防止 iPhone 个人热点因空闲自动断开",
            en: "Sends a tiny direct ping every 25 seconds while active to prevent iPhone Personal Hotspot from idling out"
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
                    .font(.body)
                Spacer(minLength: 8)
                if let trailing {
                    Text(trailing)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                }
            }
            .padding(.horizontal, 8)
            .frame(height: 28)
            .contentShape(Rectangle())
            .background(
                hover ? Color.primary.opacity(0.08) : .clear,
                in: RoundedRectangle(cornerRadius: 6, style: .continuous)
            )
        }
        .buttonStyle(.plain)
        .onHover { hover = $0 }
    }
}
