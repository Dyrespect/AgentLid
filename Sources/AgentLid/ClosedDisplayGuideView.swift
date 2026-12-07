import AgentLidCore
import AppKit
import SwiftUI

/// Native step-by-step onboarding window for the Mac App Store edition explaining how to
/// pair the optional open-source `AgentLid Helper` for closed-display operation.
struct ClosedDisplayGuideView: View {
    @ObservedObject var model: AppModel
    var onClose: () -> Void = {}

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            // Header
            HStack(spacing: 14) {
                Image(nsImage: NSApp.applicationIconImage)
                    .resizable()
                    .frame(width: 52, height: 52)

                VStack(alignment: .leading, spacing: 3) {
                    Text(L10n.pick(zh: "开启合盖保持运行", en: "Enable Closed-Display Mode"))
                        .font(.system(size: 16.5, weight: .semibold))
                    Text(L10n.pick(
                        zh: "配合开源小助手，30 秒完成一次性配置",
                        en: "One-time 30-second setup with the free open-source helper"
                    ))
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
            }

            // Live Helper Status Banner
            statusBanner

            // 1-2-3 Visual Steps
            VStack(alignment: .leading, spacing: 0) {
                GuideStepRow(
                    number: 1,
                    title: L10n.pick(zh: "获取免费开源助手", en: "Get the Open-Source Helper"),
                    detail: L10n.pick(
                        zh: "在浏览器打开官方助手页（支持国内高速下载），解压后将 AgentLid Helper.app 移入「应用程序」。",
                        en: "Open the helper page in your browser, download AgentLid Helper.app, and drag it to Applications."
                    )
                ) {
                    Button(L10n.pick(zh: "打开助手页面", en: "Open Helper Page")) {
                        model.openHelperGuidePage()
                    }
                    .controlSize(.small)
                    .buttonStyle(.borderedProminent)
                }

                Divider().padding(.leading, 44)

                GuideStepRow(
                    number: 2,
                    title: L10n.pick(zh: "双击打开，点「一键完成配置」", en: "Double-Click & Tap One-Click Setup"),
                    detail: L10n.pick(
                        zh: "按一次触控 ID 或输入密码，助手会自动完成权限授权与开机静默桥接。",
                        en: "Authenticate once with Touch ID or password. The helper configures permissions and silent launch automatically."
                    )
                ) {
                    if model.helperState == .needsSetup {
                        Button(L10n.pick(zh: "打开助手窗口", en: "Show Helper")) {
                            model.openInstalledHelperSetup()
                        }
                        .controlSize(.small)
                    }
                }

                Divider().padding(.leading, 44)

                GuideStepRow(
                    number: 3,
                    title: L10n.pick(zh: "自动联通，合盖即用", en: "Auto-Connected — Ready to Close Lid"),
                    detail: L10n.pick(
                        zh: "上方状态变绿即配置完成。之后助手会隐藏在后台，平时只需操作菜单栏的 AgentLid。",
                        en: "Once the status above turns green, you're done. The helper stays invisible in the background."
                    )
                ) {
                    EmptyView()
                }
            }
            .background(Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .strokeBorder(Color.primary.opacity(0.08), lineWidth: 0.5)
            )

            Text(L10n.pick(
                zh: "说明：即使不安装助手，AgentLid 也已完整支持开盖防休眠、定时滑块、低电保护与网络防断连；仅合盖运行因 Mac App Store 沙盒限制需由外部开源助手协助。",
                en: "Note: Awake timers, low-battery protection, and Network Keep-Alive work out of the box. Only closed-display power overrides require the optional helper due to Mac App Store sandboxing."
            ))
            .font(.system(size: 11))
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)

            HStack {
                Button(L10n.pick(zh: "重新检测", en: "Check Again")) {
                    model.checkHelperStatus()
                }
                .controlSize(.regular)

                Spacer()

                Button(L10n.pick(zh: "完成", en: "Done")) {
                    onClose()
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.regular)
                .keyboardShortcut(.defaultAction)
            }
        }
        .padding(22)
        .frame(width: 470)
        .onAppear { model.checkHelperStatus() }
    }

    @ViewBuilder
    private var statusBanner: some View {
        let info: (symbol: String, color: Color, title: String, subtitle: String) = {
            switch model.helperState {
            case .connected:
                return (
                    "checkmark.circle.fill",
                    .green,
                    L10n.pick(zh: "合盖助手已连接 · 可直接合盖运行", en: "Helper Connected · Closed-Display Ready"),
                    L10n.pick(zh: "开启 AgentLid 开关即可合上屏幕继续跑后台任务。", en: "Turn on AgentLid anytime and close your MacBook lid.")
                )
            case .needsSetup:
                return (
                    "exclamationmark.circle.fill",
                    .orange,
                    L10n.pick(zh: "已检测到 AgentLid Helper · 待完成授权", en: "Helper Detected · Finish One-Click Setup"),
                    L10n.pick(zh: "请在助手窗口点击「一键完成配置」。", en: "Click One-Click Setup inside the Helper window.")
                )
            case .disconnected:
                return (
                    "laptopcomputer",
                    .secondary,
                    L10n.pick(zh: "尚未检测到合盖助手（当前为开盖防休眠模式）", en: "Helper Not Detected (Open-Lid Mode Active)"),
                    L10n.pick(zh: "按下方 3 步安装并双击配置，配置好后此处会自动变绿。", en: "Follow the 3 steps below — this badge turns green automatically.")
                )
            }
        }()

        HStack(spacing: 10) {
            Image(systemName: info.symbol)
                .font(.system(size: 18, weight: .semibold))
                .foregroundStyle(info.color)
                .frame(width: 24)

            VStack(alignment: .leading, spacing: 2) {
                Text(info.title)
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundStyle(model.helperState.isReady ? info.color : .primary)
                Text(info.subtitle)
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .background(info.color.opacity(0.10), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
    }
}

private struct GuideStepRow<Accessory: View>: View {
    let number: Int
    let title: String
    let detail: String
    @ViewBuilder let accessory: () -> Accessory

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Text("\(number)")
                .font(.system(size: 12, weight: .bold))
                .foregroundStyle(Color.white)
                .frame(width: 22, height: 22)
                .background(Color.accentColor, in: Circle())
                .padding(.top, 1)

            VStack(alignment: .leading, spacing: 4) {
                HStack(alignment: .center, spacing: 8) {
                    Text(title)
                        .font(.system(size: 13, weight: .semibold))
                    Spacer(minLength: 4)
                    accessory()
                }
                Text(detail)
                    .font(.system(size: 11.5))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
    }
}
