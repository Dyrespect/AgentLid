<p align="center">
  <img width="112" height="112" src="assets/icon.png" alt="AgentLid 图标">
</p>

<h1 align="center">AgentLid</h1>

<p align="center">
  <strong>合上 MacBook 屏幕，AI Agent 照常干活 —— 内置网络防断连保活。</strong>
</p>

<p align="center">
  <a href="README.md">English</a> ·
  <a href="#核心能力">核心能力</a> ·
  <a href="#安装与构建">安装与构建</a> ·
  <a href="#工作原理">工作原理</a> ·
  <a href="#签名与公证发布">签名与公证发布</a>
</p>

<p align="center">
  <img src="https://img.shields.io/badge/macOS-14%2B-informational" alt="macOS 14+">
  <img src="https://img.shields.io/badge/Swift-SwiftUI%20%E5%8E%9F%E7%94%9F-orange" alt="纯 SwiftUI 原生">
  <img src="https://img.shields.io/badge/License-MIT-green" alt="MIT 协议">
</p>

<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="assets/zh-active-dark.png">
    <source media="(prefers-color-scheme: light)" srcset="assets/zh-active-light.png">
    <img width="320" alt="AgentLid 控制中心菜单栏小窗" src="assets/zh-active-light.png">
  </picture>
  &nbsp;&nbsp;
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="assets/zh-settings-dark.png">
    <source media="(prefers-color-scheme: light)" srcset="assets/zh-settings-light.png">
    <img width="420" alt="AgentLid 原生设置窗口" src="assets/zh-settings-light.png">
  </picture>
</p>

---

## 为什么做 AgentLid？

当你在 MacBook 上跑着 **Claude Code、Codex、Cursor 或本地 AI Agent**，想合上屏幕、连着 **手机热点、随身 Wi‑Fi 或车载网络** 带出门继续干活时，会撞上两个最头疼的坑：

1. **合盖强制休眠**：普通 `caffeinate` 防休眠工具只管亮屏闲置，拦不住合盖触发的硬件睡眠。
2. **移动网络空闲自动断连**：一旦 Agent 在本地思考或等你下一条指令、超过约 60～90 秒没网络流量，手机热点、随身 Wi‑Fi、车载 Wi‑Fi 都会自动踢掉合盖的 MacBook，电脑直接失联。

**AgentLid** 把这两件事放进一个像苹果自带「控制中心」一样克制干净的菜单栏小窗里，点一下拨开就能合盖拎走。

## 核心能力

- **真·合盖不休眠且更省电**：底层切换苹果原生 `pmset -a disablesleep`，同时只持系统防闲置断言（不强制点亮屏幕），合盖灭屏省电、CPU 与网卡持续在线。
- **网络防断连**：开启期间每 25 秒发一次不到 200 字节的直连心跳（绕过系统代理），彻底治好手机热点、随身 Wi‑Fi、车载网络等空闲断连。
- **纯正 macOS 控制中心质感**：纯 SwiftUI + AppKit 编写（原生 `NSGlassEffectView` 液态玻璃浮窗 + macOS 27 `NSStatusItemExpandedInterfaceDelegate` + 原生分组设置窗），零 Electron、零硬编码颜色，自动跟随中英文与浅色/深色模式。
- **控制中心胶囊时长滑块**：像系统音量/亮度条一样丝滑拖动，带触控板微震吸附，12 档覆盖 **15 分钟 ～ 12 小时 ～ 一直开启（∞）**；「**重新开盖自动关**」独立成控制中心开关，可与定时自由组合。
- **底线安全护栏**：默认开启 **20% 低电量自动恢复休眠**（插电回充 +5% 自动恢复）、启动对账真实 `pmset -g` 状态、退出软件自动复位系统休眠。
- **无常驻守护进程的免密切换**：可选一键授权，仅在 `/etc/sudoers.d/agentlid` 写入放行 `pmset -a disablesleep 0/1` 的最小规则（经 `visudo -cf` 校验），不跑 24 小时 root 后台进程，设置里随时一键撤销。

## 安装与构建

### 从源码一行构建（推荐）

需要 macOS 14 及以上与 Command Line Tools（无需打开 Xcode）：

```bash
git clone https://github.com/Dyrespect/AgentLid.git
cd AgentLid
./build.sh
cp -R build/AgentLid.app /Applications/AgentLid.app
open /Applications/AgentLid.app
```

## 合盖模式小助手（Mac App Store 版专用）

如果你使用的是 **Mac App Store 沙盒版 AgentLid**，开盖防休眠、12 档时长滑块、低电量保护与网络防断连全部开箱即用；由于苹果沙盒禁止直接改系统合盖电源开关（`pmset -a disablesleep`），真·合盖不休眠通过免费开源的配套小助手 **`AgentLid Helper.app`** 解锁（类似 Amphetamine Enhancer）：

1. 前往 [GitHub Releases](https://github.com/Dyrespect/AgentLid/releases) 下载最新版 **`AgentLid Helper.app`**（或本地执行 `APP_STORE=1 ./build.sh` 同时构建沙盒版与小助手）。
2. 把 `AgentLid Helper.app` 拖进「应用程序」并双击打开。
3. 点击 **「一键完成配置」**，验证一次触控 ID 或开机密码，自动写入最小权限 `/etc/sudoers.d/agentlid` 并开启开机静默桥接，App Store 版 AgentLid 会立刻自动联通变绿。
4. 点击 **「隐藏到后台运行」** —— 不占程序坞、不占菜单栏，内置 35 秒安全看门狗（若主程序异常退出会自动恢复正常休眠），随时可再次双击助手一键卸载并恢复默认。

## 工作原理

- **合盖开关**：执行 `/usr/bin/pmset -a disablesleep 1`（关闭或退出时恢复为 `0`）。授权 `/etc/sudoers.d/agentlid` 后走 `sudo -n` 毫秒级免密切换，未授权时自动回退系统管理员认证弹窗。
- **系统级防闲置**：调用 `IOPMAssertionCreateWithName(kIOPMAssertPreventUserIdleSystemSleep)`，避免亮屏耗电。
- **网络保活**：通过独立直连 `URLSession`（`connectionProxyDictionary = [:]`）每 25 秒向 `http://captive.apple.com/hotspot-detect.html` 发一次轻量 `HEAD` 请求。
- **隐私承诺**：零统计、零埋点、零崩溃上报。

## 出门散热提醒

- Apple Silicon 跑日常 AI 对话和轻量编辑功耗仅几瓦，放宽松包里或车座上基本不发热；
- 如果后台在跑全量编译、Docker 等满载任务，请勿把合盖的 MacBook 塞进密封厚内胆包里；
- 若意外断电导致系统残留不休眠状态，重新打开 AgentLid 会自动对账复位，也可在终端运行 `sudo pmset -a disablesleep 0`。

## 签名与公证发布

如果你有付费 Apple Developer 账号，可用内置脚本一键打出通用架构（Apple Silicon + Intel）并完成 Apple 公证的分发包：

```bash
SIGN_ID="Developer ID Application: Your Name (TEAMID)" \
NOTARY_PROFILE="AgentLidNotary" \
VERSION="1.0.0" \
./scripts/notarize.sh
```

仓库同时自带 `.github/workflows/release.yml`，推送 `v*.*.*` 标签即可自动构建、签名、公证并发布到 GitHub Releases。

## 致谢

本项目在 `pmset disablesleep`、低电量回差保护与合盖重开状态机思路上受到 MIT 开源项目 [daemonphantom/Awayke](https://github.com/daemonphantom/Awayke) 的启发，在此致谢。AgentLid 以 SwiftPM + 原生 SwiftUI 控制中心范式完全重写，并专门补齐了移动场景下的网络防断连保活与双语体验。

## 开源协议

[MIT](LICENSE)
