<p align="center">
  <img width="112" height="112" src="assets/icon.png" alt="AgentLid icon">
</p>

<h1 align="center">AgentLid</h1>

<p align="center">
  <strong>Keep AI agents running when your MacBook lid is closed — with built-in Network Keep-Alive.</strong>
</p>

<p align="center">
  <a href="README_CN.md">简体中文</a> ·
  <a href="#features">Features</a> ·
  <a href="#install">Install</a> ·
  <a href="#how-it-works">How It Works</a> ·
  <a href="#signing--notarization">Signing & Release</a>
</p>

<p align="center">
  <img src="https://img.shields.io/badge/macOS-14%2B-informational" alt="macOS 14+">
  <img src="https://img.shields.io/badge/Swift-SwiftUI%20Native-orange" alt="Native SwiftUI">
  <img src="https://img.shields.io/badge/License-MIT-green" alt="MIT License">
</p>

<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="assets/en-active-dark.png">
    <source media="(prefers-color-scheme: light)" srcset="assets/en-active-light.png">
    <img width="320" alt="AgentLid Control Center Popover" src="assets/en-active-light.png">
  </picture>
  &nbsp;&nbsp;
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="assets/en-settings-dark.png">
    <source media="(prefers-color-scheme: light)" srcset="assets/en-settings-light.png">
    <img width="420" alt="AgentLid Settings Window" src="assets/en-settings-light.png">
  </picture>
</p>

---

## Why AgentLid?

If you run **Claude Code, Codex, Cursor, or background AI agents** on a MacBook and need to close the lid, connect to a **phone hotspot, pocket Wi‑Fi, or car Wi‑Fi**, and head out, two things immediately break:

1. **macOS forces sleep on lid close** — standard `caffeinate` tools only block idle sleep, not the hardware lid-close path.
2. **Mobile networks drop idle Macs after ~60–90 seconds** — when an agent pauses to think or waits for your next prompt, phone hotspots, pocket Wi‑Fi routers, and in-car Wi‑Fi cut the connection and your closed MacBook goes offline.

**AgentLid** fixes both inside a tiny, zero-bloat macOS menu bar popover designed to look and feel like Apple's own Control Center.

## Features

- **True Lid-Closed Operation** — toggles Apple's `pmset -a disablesleep` cleanly while holding a system-sleep assertion (not display-wake), so your screen stays off to save battery while CPU and Wi‑Fi stay alive.
- **Network Keep-Alive** — sends a lightweight direct `HEAD` ping (`< 200 bytes`, bypassing system proxies) every 25 seconds while active so phone hotspots, pocket Wi‑Fi, and car Wi‑Fi never idle out.
- **Native macOS Control Center UI** — built in pure SwiftUI + AppKit (`NSGlassEffectView` Liquid Glass panel + macOS 27 `NSStatusItemExpandedInterfaceDelegate` + native grouped `Settings`), zero Electron, zero hardcoded RGB colors, automatic English & Simplified Chinese.
- **Control Center Duration Slider** — drag smoothly with haptic detents from **15m to 12h or Forever (`∞`)**, plus an independent **Auto-Off on Reopen** toggle that can be combined with any timer.
- **Safety Guardrails** — automatic low-battery cutoff (defaults to **20%**, resumes on AC after +5% hysteresis), startup `pmset -g` reconciliation, and automatic sleep restoration on quit.
- **Zero-Daemon Passwordless Toggle** — optional one-click authorization writes a minimal `/etc/sudoers.d/agentlid` rule restricted strictly to `pmset -a disablesleep 0` and `1` (validated with `visudo -cf`). No 24/7 root daemon runs, and you can revoke it anytime from Settings.

## Install

### Build from Source (Recommended)

Requires macOS 14+ and Xcode Command Line Tools (no Xcode GUI needed):

```bash
git clone https://github.com/Dyrespect/AgentLid.git
cd AgentLid
./build.sh
cp -R build/AgentLid.app /Applications/AgentLid.app
open /Applications/AgentLid.app
```

## Closed-Display Helper

If you installed **AgentLid from the Mac App Store**, awake timers, low-battery protection, and Network Keep-Alive work out of the box inside Apple's App Sandbox. Because Mac App Store sandboxing prevents modifying system lid-sleep (`pmset -a disablesleep`), closed-display mode is powered by the free, open-source companion **`AgentLid Helper.app`** (similar to Amphetamine Enhancer):

1. Download **`AgentLid Helper.app`** from [GitHub Releases](https://github.com/Dyrespect/AgentLid/releases) (or build both locally with `APP_STORE=1 ./build.sh`).
2. Drag `AgentLid Helper.app` into `/Applications` and double-click it.
3. Click **One-Click Setup** and authenticate once with Touch ID / password. It writes the narrow `/etc/sudoers.d/agentlid` rule, enables silent background launch at login, and automatically connects to AgentLid.
4. Click **Run in Background** — zero Dock icon, zero menu bar icon, and a built-in 35-second safety watchdog automatically restores normal sleep if AgentLid ever exits unexpectedly. You can uninstall and restore defaults with one click inside the Helper anytime.

## How It Works

- **Lid-close override**: Runs `/usr/bin/pmset -a disablesleep 1` (and `0` on off/quit). Uses `sudo -n` if you authorized `/etc/sudoers.d/agentlid`, or falls back to standard macOS admin authentication (`osascript`).
- **System-only wake assertion**: Uses `IOPMAssertionCreateWithName(kIOPMAssertPreventUserIdleSystemSleep)` instead of forcing the display awake, minimizing battery drain on the go.
- **Network keep-alive**: Uses an ephemeral direct `URLSession` (`connectionProxyDictionary = [:]`) to send a tiny `HEAD` request to `http://captive.apple.com/hotspot-detect.html` every 25 seconds while active.
- **Privacy**: Zero analytics, zero crash reporting, zero telemetry.

## Safety Notes

- Light AI agent workloads (API streaming, chat, editing) typically draw only a few watts on Apple Silicon and are safe in a loosely ventilated bag or on a car seat.
- Avoid sealing a closed MacBook inside a tight, insulated sleeve during heavy local builds (Xcode, Docker, full test suites).
- If your Mac ever loses power while active, relaunching AgentLid automatically reconciles `SleepDisabled`, or run `sudo pmset -a disablesleep 0` in Terminal.

## Signing & Notarization

If you have a paid Apple Developer account and want to distribute signed & notarized universal builds:

```bash
SIGN_ID="Developer ID Application: Your Name (TEAMID)" \
NOTARY_PROFILE="AgentLidNotary" \
VERSION="1.0.0" \
./scripts/notarize.sh
```

A ready-to-use GitHub Actions workflow is also included at `.github/workflows/release.yml` (triggered on `v*.*.*` tags).

## Acknowledgments

Inspired by [daemonphantom/Awayke](https://github.com/daemonphantom/Awayke) (MIT), which pioneered the clean `pmset disablesleep` + low-battery hysteresis and lid-reopen session patterns on macOS. AgentLid is a ground-up SwiftPM/SwiftUI rewrite focused on native macOS Control Center ergonomics and mobile network keep-alive reliability for background AI agents.

## License

[MIT](LICENSE)
