<div align="center">

# RemoKey

**Xiaomi Bluetooth Remote 2 Pro → a full macOS control console**
Command AI to write code from your couch: hold the voice key and talk to type directly; 13 keys mapped to any Mac action.

[![CI](https://github.com/maydaychen/remokey-macos/actions/workflows/ci.yml/badge.svg)](https://github.com/maydaychen/remokey-macos/actions/workflows/ci.yml)
[![Release](https://img.shields.io/github/v/release/maydaychen/remokey-macos?display_name=tag&sort=semver&color=blue)](https://github.com/maydaychen/remokey-macos/releases)
[![macOS 14+](https://img.shields.io/badge/macOS-14%2B-000000?logo=apple&logoColor=white)](https://www.apple.com/macos/)
[![Swift 6](https://img.shields.io/badge/Swift-6-F05138?logo=swift&logoColor=white)](https://swift.org)
[![License: MIT](https://img.shields.io/badge/License-MIT-yellow)](LICENSE)
[![zero dependency](https://img.shields.io/badge/dependencies-0-brightgreen)](Package.swift)

[中文](README.md) · **English**

<img src="docs/screenshot-main.png" alt="RemoKey settings UI" width="720">

</div>

> **RemoKey** turns a Xiaomi Bluetooth Remote 2 Pro into a full macOS controller. Hold the
> voice key and talk — your speech is typed into the focused field via a private ATVV audio
> channel and an IME. The 13 physical keys map to keystrokes, window switching, tab jumping,
> a mouse mode, per-app profiles, and an "approve/reject" layer for AI coding agents. Native
> Swift 6, zero third-party dependencies.

---

## Why this exists

A remote you can use lying on the couch to drive an AI agent in your terminal: talk to write
code, use the D-pad to scroll results, one key to approve/reject the agent's changes. This
Xiaomi remote is cheap, feels great, and has a microphone. Over Bluetooth, its keys and voice
are two independent channels — perfect for a Mac to fully take over.

## Features

- **Voice input** — hold the voice key and talk to the remote; text lands in the focused
  field. It flows through the remote's built-in mic → ATVV private GATT → IMA ADPCM decode →
  BlackHole virtual audio device → Doubao IME, all automatically.
- **13 keys × multiple triggers** — every key supports tap / hold / double / layer / gesture
  (OK + direction), squeezing dozens of action slots out of one remote. The default config
  has **zero chord combos** (fully serialized, one-thumb operation); simultaneous-press
  gestures remain available for power users to configure.
- **App control mode** — the TV key enters a per-app advanced layer with a HUD hint;
  direction / OK / back / volume ± then run that app's dedicated actions inside the mode.
- **AI approval layer** — in terminal apps, OK = approve, back = reject, volume ± = switch
  agent, menu = Shift+Tab; tailored to AI coding agents' confirmation flow.
- **Window switcher** — the menu key pops an overlay; left/right selects a window, up/down
  widens the scope (current app → all apps), OK confirms, back closes.
- **Self-healing health checks** — `--doctor` diagnoses and fixes common issues with
  permissions, BlackHole, and leftover key mappings in one shot.
- **Configuration import** — preview profile replacement counts before importing JSON; undo the latest import during the current run, until another configuration save succeeds.
- **Preset library** — built-in profiles for Ghostty / WeChat / browsers / video players,
  with an overlay-inheritance model, one-click import, and JSON export for sharing.
- **Zero dependencies** — all native frameworks (CoreBluetooth / IOKit / CoreGraphics /
  AVFoundation / SwiftUI); no third-party packages.

Choose a global voice-tool preset on the Voice page to save its trigger key, trigger mode, and input-method behavior. Bageshuo and Typeless use `Fn + tap`; the Doubao preset uses right Option in hold mode. Match these settings in the voice tool. Advanced settings remain editable. Per-app exceptions live under Profiles → app → Voice settings, with an option to restore global inheritance. Existing configurations retain their values and appear as custom until a preset is selected.

The Typeless preset follows its [official Dictate guide](https://www.typeless.com/help/quickstart/dictate). The Bageshuo preset uses this project's existing compatible configuration. Applying a preset does not modify third-party tool settings.

## App key presets and voice-tool integration

App key presets control the target app; voice tools recognize speech and insert text. These are independent. The lists below describe the configurations provided by the project, not a claim that every tool and version has passed real-world acceptance testing.

### Built-in app presets

| Category | App | Bundle ID | Main bindings |
| --- | --- | --- | --- |
| AI / terminal | Ghostty | `com.mitchellh.ghostty` | Codex / Claude Code selection, confirm, interrupt, clear line, and tab switching |
| AI desktop | Codex | `com.openai.codex` | Task tabs, selection, confirm, back, and focus input |
| AI desktop | ChatGPT | `com.openai.chat` | Send, stop generation, search / history, and focus input |
| AI desktop | Claude | `com.anthropic.claudefordesktop` | Tab switching, selection, confirm, back, and focus input |
| Browser | Google Chrome | `com.google.Chrome` | Tab switching, paging, back, address bar, and search |
| Browser | Safari | `com.apple.Safari` | Tab switching, paging, back, address bar, and search |
| Messaging | WeChat | `com.tencent.xinWeChat` | Conversation navigation, send, next unread, and search; File Transfer macro needs device validation |
| Messaging / meeting | Feishu | `com.electron.lark` | `⌘+Enter` send, search, and tabs; meeting mute shortcut needs device validation |
| Video | IINA | `com.colliderli.iina` | Play / pause, seek, full screen, and subtitles |
| Video | VLC | `org.videolan.vlc` | Play / pause, seek, full screen, and subtitle track |
| Presentation | Keynote | `com.apple.iWork.Keynote` | Previous / next slide, start presentation, and black screen |
| Presentation | Microsoft PowerPoint | `com.microsoft.Powerpoint` | Previous / next slide, start presentation, and black screen |
| Meeting | Zoom | `us.zoom.xos` | Microphone mute / unmute and camera toggle |
| Meeting | Tencent Meeting | `com.tencent.meeting` | Microphone mute; confirm the shortcut against the installed app version |

Web content such as YouTube uses the Chrome or Safari preset. RemoKey does not currently switch profiles by website.

### One-click voice-tool presets

| Tool | Configuration applied in RemoKey | Basis and requirements |
| --- | --- | --- |
| NetEase Bageshuo | `Fn + tap`, no input-method switch | Uses the project's existing configuration; Bageshuo must use Fn to start and stop dictation |
| Typeless | `Fn + tap`, no input-method switch | Based on the [official Dictate guide](https://www.typeless.com/help/quickstart/dictate); match any customized shortcut |
| Doubao Input Method | Right Option in hold mode, automatic input-method switch | Configure the same key and trigger mode in Doubao |

These are the only three one-click voice presets currently provided. Applying one saves RemoKey's trigger settings without modifying the third-party tool. Automated checks cover configuration persistence, switching, and per-app inheritance. End-to-end remote-microphone-to-text acceptance has not been completed for all three tools; preset availability is not full compatibility certification.

### Custom voice-tool integration

Other tools, such as superwhisper, can be configured through Custom settings. They must accept a matching trigger shortcut and, for the remote microphone, BlackHole audio input. These tools have no one-click preset and have not completed compatibility acceptance. Microphone selection alone does not establish a working end-to-end voice path.

### Generic AI CLI key mappings

Codex CLI, Claude Code, Gemini CLI, aider, and opencode can use the generic App control mode to send option navigation, confirmation, rejection / interruption, and tab-switching shortcuts. This is terminal keyboard control, not speech recognition or API integration; behavior depends on the target CLI and terminal shortcut settings.

The running-app picker accepts regular window apps and top-level menu-bar / accessory apps while excluding internal WebKit, GPU, and Networking helpers. Generic integration does not mean every third-party release has been validated on hardware; use the shortcut settings provided by the installed app version when they differ.

## Architecture at a glance

```
┌─────────── Remote (BLE) ───────────┐
│  Channel 1: keys = standard HID     │
│  Channel 2: voice = ATVV GATT svc   │
└───────────────┬───────────────────┘
                │
┌───────────────▼─── RemoKey ───────────────────────────┐
│ HIDEngine        CoreBluetooth/ATVV                    │
│ (hidutil relay    (handshake→ADPCM decode→PCM)         │
│  + CGEventTap)         │                               │
│      │                 │                               │
│ MappingEngine     AudioBridge                          │
│ (layers/hold/dbl/  (PCM→BlackHole virtual device)      │
│  gesture/per-app)      │                               │
│      │                 ▼                               │
│ ActionSystem      Doubao IME picks BlackHole as mic→text│
│ (keys/window/tab/                                      │
│  focus/mouse/macro/script)                             │
└────────────────────────────────────────────────────────┘
```

On the BLE link, keys and voice are two non-interfering channels: keys go over standard HID,
remapped at the device level with `hidutil` to a side-effect-free relay key, then captured and
parsed by a `CGEventTap`; voice goes over the ATVV private GATT service, connected directly by
CoreBluetooth without the system taking it over. See [DESIGN.md](DESIGN.md) (Chinese).

## Quick start

```bash
# 1. Build (Command Line Tools only, no full Xcode needed)
./build.sh
.build/miremote --self-test      # the built-in self-test should be all green

# 2. Build an anonymous open-source package (or Apple Development package with REMOKEY_TEAM_ID)
./scripts/package.sh --anonymous
./scripts/make-dmg.sh --anonymous

# Optional: Apple Development local build (requires your own Team ID)
REMOKEY_TEAM_ID="<YOUR_TEAM_ID>" ./scripts/setup-signing.sh
REMOKEY_TEAM_ID="<YOUR_TEAM_ID>" ./scripts/package.sh   # output name includes -development

# 3. First launch: the wizard walks you through Bluetooth / Input Monitoring / Accessibility
```

> Use `./build.sh` (direct `swiftc`) rather than `swift build`: CLT ships without XCTest, so
> tests are compiled into the binary and run via `--self-test`. To preview just the GUI, use
> `.build/miremote --ui-preview`.

## Key cheat sheet

| Key | Tap | Hold |
|---|---|---|
| D-pad ↑↓←→ | Move cursor | Continuous move |
| OK | Return | — (customizable; some app presets = Ctrl+C, etc.) |
| Back | Delete / close overlay | — |
| Home | Show desktop | Mapping tutorial overlay for current app |
| Menu | Window switcher overlay | Full system function-menu overlay |
| TV | Enter/exit App control mode | App wheel (release after popping; direction to pick an app, OK / press TV again to confirm, back to cancel, auto-closes in 3s) |
| Volume ± | Volume (inside control mode = prev/next) | Continuous adjust |
| Voice | Hold to talk → text | — |
| Power | Display sleep | Toggle mouse mode (D-pad moves pointer, OK = click) |

**Lost? Hold the menu key for 1.5s = escape hatch**: no matter which layer you're in or which
overlay is open, it force-clears all layers, exits App control mode, and closes every overlay,
returning to the base state (hardcoded fallback, unaffected by config).

Layer-active / mouse-mode / voice-recording — all three hidden states are shown in sync via the
menu-bar icon color and an on-screen corner badge. The double-tap window defaults to 250ms and
only applies to keys with a configured double-tap action (e.g. the TV key in the Zoom preset);
all other keys respond to a short press with zero delay. Full trigger model and default config
are in [DESIGN.md §3](DESIGN.md) (Chinese).

## Screenshots

![RemoKey settings UI](docs/screenshot-main.png)

_(voice-typing demo GIF to come)_

## FAQ

**Keys stopped working after an upgrade?** Changing the bundle identifier or signing identity, or
upgrading an anonymous ad-hoc open-source build, can cause macOS to ask for permission repair. In
System Settings → Privacy & Security → Input Monitoring / Accessibility, remove RemoKey and add it
again, then quit and relaunch. Key settings are stored separately and are preserved.

**Why does voice need BlackHole?** The remote mic's audio is first decoded to PCM, which needs a
virtual audio device to feed the IME as a microphone. After installing
[BlackHole 2ch](https://existential.audio/blackhole/) (free), set the microphone to BlackHole 2ch
in your voice tool. Automatic routing temporarily selects BlackHole as the system input and restores it afterward; manual routing leaves the system input unchanged.

The Mac microphone mode only triggers the voice tool and uses the microphone selected by that tool, without requiring BlackHole. Off mode neither forwards remote audio nor triggers the tool. Mode and gain changes apply to the next voice session; an active session still finishes normally.

**What if configuration cannot be parsed?** Settings show a warning while using defaults. Before the next save, RemoKey preserves the original bytes in a unique `config.broken-<UUID>.json` file beside the configuration. If reading or backing up fails, the original is not overwritten. Configuration import and preset application each offer one in-session undo; a later successful edit invalidates the older undo so it cannot erase newer changes.

**Remote/keyboard keys misbehaving after quitting?** RemoKey clears the `hidutil` relay mapping
on quit; if an abnormal exit leaves it behind, run
`hidutil property --set '{"UserKeyMapping":[]}'` in a terminal to restore.

**What happens during password entry?** When Secure Event Input is detected, RemoKey switches
to a device protection mapping: the D-pad, OK (Return), and volume keys retain native behavior;
other custom keys are silenced. Back, custom shortcuts, and gestures pause, and pending macros,
mouse mode, and control overlays are cleared. The ATVV voice path remains independent.
Normal mappings return when secure input ends and the arrow, Return, and volume keys are
released, unless you manually paused the remote. Holding these keys on a physical keyboard
also delays restoration. The
menu-bar health hint and health check show the protection state. Detection runs roughly every
200 ms; detection and mapping changes are not atomic, so a brief transition window remains.
If the protection mapping cannot be installed, RemoKey asks you to use a physical keyboard
temporarily and retries automatically.

## Install (distribution build)

Requires macOS 14 or later. Starting with 0.2.1, distribution packages are Universal binaries containing both Apple Silicon (arm64) and Intel (x86_64) code.

If someone hands you a `.dmg` or `.zip`:

1. Open the DMG and drag `RemoKey.app` into Applications (or unzip `.zip` and drag it in), and
   verify `SHA256SUMS.txt` when downloading from GitHub Releases.
2. Public releases use **anonymous open-source builds**: `RemoKey.app` is locally ad-hoc signed
   (`Signature=adhoc`, `TeamIdentifier=not set`, no Developer ID certificate or Apple notarization),
   and the outer `.dmg` container is unsigned. On first launch, macOS warns that the app is not
   notarized:
   - **Recommended (System Settings)**: Click **Done**, open **System Settings -> Privacy & Security**,
     scroll down, and click **Open Anyway**.
   - **Alternative (Terminal, after verifying `SHA256SUMS.txt`)**: Run
     `xattr -d com.apple.quarantine /Applications/RemoKey.app` once before opening.
3. Grant the three permissions in the wizard — Bluetooth / Input Monitoring / Accessibility. If a
   change doesn't take effect, quit and relaunch once (note: clicking the red window button only
   closes the window, not the app — choose Quit from the menu-bar icon, then relaunch).
4. Upgrading an ad-hoc build may require re-approving permissions in System Settings; see the FAQ
   above if keys or access stop working (your configuration is preserved).
5. Remote won't connect: hold **Home + Back for 3s** until the indicator blinks to enter pairing,
   then connect it in System Bluetooth; don't run Xiaomi's official "Remote Assistant" at the same
   time (it grabs the device).

Voice typing additionally needs BlackHole 2ch and the Doubao IME; see the FAQ above.

The first upgrade from `MiRemote` to `RemoKey` uses a new bundle identifier, so macOS treats it as
a new app and asks for Bluetooth, Input Monitoring, and Accessibility again. RemoKey migrates the
old app preferences; configuration and statistics remain in the compatibility directory
`~/Library/Application Support/MiRemote/` and are not discarded by the rename.

<!-- Homebrew tap (planned for v2):
brew install --cask godarrenw/tap/miremote -->

## Roadmap

This is the v0.1.0 public preview; the core voice pipeline and key engine are proven on real
hardware. What's next:

- **Homebrew cask distribution** — one-line `brew install --cask`, no more right-click-to-open.
- **Custom signed distribution** — optional `--distribution` and notarization scripts exist for
  maintainers who supply their own `REMOKEY_TEAM_ID` and Notary credentials.
- **Key self-learning** — a "press a key to identify it" flow in the UI so the usage table adapts
  to different firmware from measured reports.
- **More built-in presets** — profiles for video / meetings / reading, open to community PRs.
- **Robustness polish** — narrow known limitations like the Secure-Input D-pad leak, expand
  fault-injection coverage.

Full milestones and design trade-offs are in [DESIGN.md §9](DESIGN.md) and
[TESTPLAN.md](TESTPLAN.md) (Chinese).

## Acknowledgments

- [godarrenw/mi_remote_control](https://github.com/godarrenw/mi_remote_control) — original upstream `MiRemote` project (`MiRemote contributors`) upon which `RemoKey` is built.
- ATVV protocol & IMA ADPCM decoding concepts inspired by open-source Android TV voice remote references.
- [BlackHole](https://existential.audio/blackhole/) — free open-source virtual audio device (GPLv3).

## License

[MIT](LICENSE) © RemoKey contributors
