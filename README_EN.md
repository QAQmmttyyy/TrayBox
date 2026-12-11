<div align="center">
  <img src="docs/icon.png" width="84" height="84" alt="TrayBox" />
  <h1>TrayBox</h1>
  <p><strong>A lightweight, restrained, native macOS menu bar tray overflow box.</strong></p>
  <p>
    <a href="https://github.com/QAQmmttyyy/TrayBox/releases/latest">Download v0.2.0 Universal</a>
    &nbsp;·&nbsp;
    <span>Zero Screen Recording Permission</span>
    &nbsp;·&nbsp;
    <span>Apple Notarized</span>
    &nbsp;·&nbsp;
    <span>macOS 14+ (Apple Silicon &amp; Intel)</span>
  </p>
  <p>
    <a href="README.md">简体中文</a> &nbsp;|&nbsp; <strong>English</strong>
  </p>
</div>

https://github.com/user-attachments/assets/bf463c80-de3c-4c7c-a2d5-f19ccb90f90f

<p align="center">
  <img src="docs/preview.png" alt="TrayBox Desktop Showcase" width="860" />
</p>

## Why TrayBox

On MacBooks with a notch or setups crowded with status bar utilities, menu bar icons easily get pushed behind the notch and vanish. Most traditional menu bar managers rely on **Screen Recording permission** to capture pixels from the menu bar, which triggers recurring permission prompts on macOS 15+.

TrayBox takes a cleaner architectural path: **zero screen capture, zero screen recording**. It uses only the native macOS **Accessibility** interface to inspect and trigger hidden status items—lightweight, privacy-preserving, and ready out of the box.

## Core Experience

| Feature | Description |
| --- | --- |
| **Native Inline Menus** | Click any item marked with `›` to open its real `NSMenu` right beside the TrayBox popover—no need to rearrange your menu bar. |
| **Instant Teleport for Dynamic Popups** | Apps without static menus (Electron, Flutter, Control Center items, etc.) are briefly moved to the visible area to summon their popup, then restored automatically. |
| **Keyboard-First Navigation** | Press `^⌥T` globally, type to filter, move with arrow keys, hit `↩` to trigger, or `Esc` to clear/dismiss. |
| **One-Click Pin to Visible Bar** | Right-click any hidden item and choose **"移到顶栏可见区"** (Move to Visible Area) to keep frequent tools on the right of the notch. |
| **Native & Lightweight** | Pure Swift, Universal Binary under 1 MB, Developer ID signed and Apple Notarized. |

## Privacy & Permission Boundary

<p align="center">
  <img src="docs/permission-explained.png" alt="TrayBox Privacy Architecture" width="860" />
</p>

If Accessibility permission has not been granted yet on first launch, TrayBox provides a direct one-click onboarding prompt inside the popover:

<p align="center">
  <img src="docs/permission-guide.png" alt="TrayBox Permission Onboarding" width="860" />
</p>

<details>
<summary>Technical Implementation &amp; Auditable Boundaries (click to expand)</summary>

- **Permission scope**: Only checks `AXIsProcessTrusted` (Accessibility). Never requests `CGWindowListCreateImage` Screen Recording, Input Monitoring, or Full Disk Access.
- **Tray enumeration**: Combines `CGWindowListCopyWindowInfo` (reads only status bar window geometry/bounds, never pixel buffers) with `AXUIElement` (`AXExtrasMenuBar`) to read app identities and native menu trees.
- **Dual-path triggering**: Static-menu apps open asynchronously in place via `AXPress`; offscreen dynamic-popup apps are temporarily repositioned via WindowServer window movement, triggered with controlled pointer events, and restored automatically.
- **Global shortcut**: `^⌥T` uses macOS Carbon `RegisterEventHotKey`—no keyboard monitoring permission needed.
- **Launch at login**: Writes only a single plist for TrayBox under `~/Library/LaunchAgents/`.

</details>

## Installation

### Option 1: Homebrew Cask (Recommended)

```bash
brew install --cask QAQmmttyyy/tap/traybox
```

### Option 2: Download Notarized DMG

Download `TrayBox-v0.2.0-universal.dmg` from [GitHub Releases](https://github.com/QAQmmttyyy/TrayBox/releases) and drag **TrayBox.app** into **Applications** (Developer ID signed and notarized with stapled ticket—no Gatekeeper warnings).

### Option 3: Build from Source

```bash
git clone https://github.com/QAQmmttyyy/TrayBox.git
cd TrayBox
./scripts/build-and-install.sh
```

> To build a signed &amp; notarized Universal `.dmg` / `.zip`, run `./scripts/package-release.sh 0.2.0 2` (supports `NOTARY_PROFILE`).

## License

[MIT License](LICENSE)

<sub>Demo BGM: "Getting it Done" by Kevin MacLeod (incompetech.com), licensed under [Creative Commons: By Attribution 4.0](https://creativecommons.org/licenses/by/4.0/).</sub>
