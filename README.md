<div align="center">
  <img src="docs/icon.png" width="84" height="84" alt="TrayBox" />
  <h1>TrayBox</h1>
  <p><strong>轻量、克制、原生级的 macOS 菜单栏收纳盒。</strong></p>
  <p>
    <a href="https://github.com/QAQmmttyyy/TrayBox/releases/latest">下载 v0.2.0 Universal</a>
    &nbsp;·&nbsp;
    <span>零屏幕录制权限</span>
    &nbsp;·&nbsp;
    <span>Apple 官方公证</span>
    &nbsp;·&nbsp;
    <span>macOS 14+ (Apple Silicon &amp; Intel)</span>
  </p>
  <p>
    <strong>简体中文</strong> &nbsp;|&nbsp; <a href="README_EN.md">English</a>
  </p>
</div>

https://github.com/user-attachments/assets/bf463c80-de3c-4c7c-a2d5-f19ccb90f90f

<p align="center">
  <img src="docs/preview.png" alt="TrayBox Desktop Showcase" width="860" />
</p>

## 为什么做 TrayBox

在配备刘海的 Mac 或挂满状态栏工具的工作流里，菜单栏图标很容易挤到刘海后面直接「消失」；而传统菜单栏工具往往依赖**屏幕录制权限**来截取顶栏画面，在 macOS 15+ 上容易触发周期性权限确认弹窗。

TrayBox 换了一条更干净的路径：**完全不截屏、不录屏**，仅凭系统原生的「辅助功能」接口识别并触发被隐藏的菜单栏项——结构轻量、零隐私负担、启动即用。

## 核心体验

| 特性 | 说明 |
| --- | --- |
| **原位原生菜单** | 点击带 `›` 的应用，直接在折叠盒旁弹出该应用的真实 `NSMenu`，无需移动顶栏图标。 |
| **动态弹窗瞬移唤起** | 对无静态菜单的应用（Electron / Flutter / 控制中心项等），瞬间移至顶栏可见区触发后自动归位。 |
| **键盘极速直达** | `^⌥T` 全局呼出后直接输入筛选，方向键移动，`↩` 触发，`Esc` 清空或关闭。 |
| **一键常驻可见区** | 右键任意隐藏项选择「移到顶栏可见区」，将高频应用保留在刘海右侧。 |
| **原生轻量** | 纯 Swift 编写，Universal Binary 安装包不足 1 MB，已签名并通过 Apple 公证。 |

## 隐私与权限边界

<p align="center">
  <img src="docs/permission-explained.png" alt="TrayBox Privacy Architecture" width="860" />
</p>

首次启动若尚未授予「辅助功能」权限，面板内会提供一步直达引导：

<p align="center">
  <img src="docs/permission-guide.png" alt="TrayBox Permission Onboarding" width="860" />
</p>

<details>
<summary>技术实现与可审计边界（点击展开）</summary>

- **权限范围**：仅调用 `AXIsProcessTrusted`（辅助功能），不申请 `CGWindowListCreateImage` 屏幕录制权限，不申请输入监控或完全磁盘访问权限。
- **托盘枚举**：结合 `CGWindowListCopyWindowInfo`（仅读取状态栏窗口几何坐标，不含像素画面）与 `AXUIElement`（`AXExtrasMenuBar`）读取应用标识与原生菜单树。
- **双路径触发**：静态菜单应用通过 `AXPress` 异步原地弹出；动态弹窗类离屏图标通过 WindowServer 窗口移位与可控鼠标事件唤起后自动归位。
- **全局快捷键**：`^⌥T` 基于 macOS Carbon `RegisterEventHotKey` 实现，无需键盘监听权限。
- **开机自启**：仅在 `~/Library/LaunchAgents/` 写入本应用启动 plist。

</details>

## 安装

### 方式一：Homebrew Cask（推荐）

```bash
brew install --cask QAQmmttyyy/tap/traybox
```

### 方式二：下载公证版安装包

前往 [GitHub Releases](https://github.com/QAQmmttyyy/TrayBox/releases) 下载 `TrayBox-v0.2.0-universal.dmg`，拖入 **Applications** 即可直接打开（已通过 Apple Developer ID 签名与公证装订，零未知开发者警告）。

### 方式三：源码编译

```bash
git clone https://github.com/QAQmmttyyy/TrayBox.git
cd TrayBox
./scripts/build-and-install.sh
```

> 如需自行构建签名并公证的 Universal `.dmg` / `.zip`，可执行 `./scripts/package-release.sh 0.2.0 2`（支持 `NOTARY_PROFILE`）。

## 开源协议

[MIT License](LICENSE)

<sub>Demo BGM: "Getting it Done" by Kevin MacLeod (incompetech.com), licensed under [Creative Commons: By Attribution 4.0](https://creativecommons.org/licenses/by/4.0/).</sub>
