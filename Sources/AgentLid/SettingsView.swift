import AgentLidCore
import AppKit
import SwiftUI

struct SettingsView: View {
    @ObservedObject var model: AppModel

    var body: some View {
        Form {
            Section {
                Toggle(
                    L10n.pick(zh: "网络防断连", en: "Network Keep-Alive"),
                    isOn: Binding(
                        get: { model.keepNetworkAlive },
                        set: { model.setKeepNetworkAlive($0) }
                    )
                )
                Picker(
                    L10n.pick(zh: "低电量自动恢复休眠", en: "Low-Battery Auto-Off"),
                    selection: Binding(
                        get: { model.threshold },
                        set: { model.setThreshold($0) }
                    )
                ) {
                    Text(L10n.pick(zh: "关闭", en: "Off")).tag(0)
                    Text(L10n.pick(zh: "低于 10%", en: "Below 10%")).tag(10)
                    Text(L10n.pick(zh: "低于 20%（推荐）", en: "Below 20% (Recommended)")).tag(20)
                    Text(L10n.pick(zh: "低于 30%", en: "Below 30%")).tag(30)
                }
            } header: {
                Text(L10n.pick(zh: "出门护栏", en: "On the Go"))
            } footer: {
                Text(L10n.pick(
                    zh: "合盖开启期间每 25 秒发一次极轻量直连心跳，防止手机热点、随身 Wi‑Fi、车载网络等因空闲断连；使用电池且电量低于设定值时自动恢复系统休眠。",
                    en: "Sends a tiny direct ping every 25s while active so hotspots, pocket Wi‑Fi, or car Wi‑Fi stay connected. Automatically restores sleep when battery drops below the limit."
                ))
                .font(.callout)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.leading)
                .frame(maxWidth: .infinity, alignment: .leading)
            }

            Section(L10n.pick(zh: "通用", en: "General")) {
                Toggle(
                    L10n.pick(zh: "开机时自动打开", en: "Launch at Login"),
                    isOn: Binding(
                        get: { model.launchAtLogin },
                        set: { model.setLaunchAtLogin($0) }
                    )
                )
                Toggle(
                    L10n.pick(zh: "菜单栏显示状态文字", en: "Show Status in Menu Bar"),
                    isOn: Binding(
                        get: { model.showMenuText },
                        set: { model.setShowMenuText($0) }
                    )
                )
            }

            #if APP_STORE
            Section {
                LabeledContent(L10n.pick(zh: "合盖助手状态", en: "Closed-Display Helper")) {
                    HStack(spacing: 10) {
                        switch model.helperState {
                        case .connected:
                            Label(L10n.pick(zh: "已连接", en: "Connected"), systemImage: "checkmark.circle.fill")
                                .foregroundStyle(.green)
                            Button(L10n.pick(zh: "查看指南…", en: "Guide…")) {
                                model.openClosedDisplayGuide()
                            }
                        case .needsSetup:
                            Label(L10n.pick(zh: "待完成授权", en: "Needs Setup"), systemImage: "exclamationmark.circle.fill")
                                .foregroundStyle(.orange)
                            Button(L10n.pick(zh: "去配置…", en: "Set Up…")) {
                                model.openClosedDisplayGuide()
                            }
                            .buttonStyle(.borderedProminent)
                        case .disconnected:
                            Text(L10n.pick(zh: "未安装", en: "Not Installed"))
                                .foregroundStyle(.secondary)
                            Button(L10n.pick(zh: "配置指南…", en: "Set Up…")) {
                                model.openClosedDisplayGuide()
                            }
                            .buttonStyle(.borderedProminent)
                        }
                    }
                }
            } header: {
                Text(L10n.pick(zh: "合盖运行扩展", en: "Closed-Display Extension"))
            } footer: {
                Text(L10n.pick(
                    zh: "Mac App Store 沙盒版原生支持开盖防休眠与网络防断连；配合免费开源的 AgentLid Helper 可解锁真·合盖不休眠。",
                    en: "The Mac App Store edition includes awake timers and Network Keep-Alive out of the box. Pair with the free open-source AgentLid Helper for closed-display mode."
                ))
                .font(.callout)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.leading)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            #else
            Section {
                LabeledContent(L10n.pick(zh: "一键免密切换", en: "Passwordless Toggle")) {
                    if model.passwordlessReady {
                        HStack(spacing: 10) {
                            Label(L10n.pick(zh: "已授权", en: "Authorized"), systemImage: "checkmark.circle.fill")
                                .foregroundStyle(.green)
                            Button(L10n.pick(zh: "撤销…", en: "Revoke…")) {
                                model.revokePasswordless()
                            }
                        }
                    } else {
                        Button(L10n.pick(zh: "授权并开启…", en: "Authorize…")) {
                            model.setupPasswordless()
                        }
                        .buttonStyle(.borderedProminent)
                    }
                }
            } header: {
                Text(L10n.pick(zh: "系统权限", en: "Permissions"))
            } footer: {
                Text(L10n.pick(
                    zh: "仅通过 \(SudoersRule.filePath) 放行 pmset -a disablesleep 0 与 1，不运行常驻后台进程，随时可一键撤销。",
                    en: "Permits only '/usr/bin/pmset -a disablesleep 0' and '1' via \(SudoersRule.filePath). No background daemon runs, and you can revoke it anytime."
                ))
                .font(.callout)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.leading)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            #endif
        }
        .formStyle(.grouped)
        .frame(width: 450, height: 468)
        .onAppear { model.refreshPermissionsAndLoginItem() }
    }
}
