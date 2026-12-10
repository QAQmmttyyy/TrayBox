# TrayBox

轻量原生 macOS 菜单栏托盘收纳盒——**无需屏幕录制权限**，**已通过 Apple 官方公证**，支持 Apple Silicon & Intel。

<p align="center">
  <a href="https://github.com/QAQmmttyyy/TrayBox/releases/download/v0.2.0/TrayBox-demo.mp4">
    <img src="docs/video-poster.png" alt="点击观看 TrayBox 1080p 60fps 完整演示视频（26s）" width="800" />
  </a>
</p>

<p align="center">
  <sub>▲ 点击封面观看 <b>1080p · 60fps 完整产品演示视频（26 秒）</b>（或查看仓库内 <a href="docs/TrayBox-demo.mp4"><code>docs/TrayBox-demo.mp4</code></a>）</sub>
</p>

## 为什么做 TrayBox？

在 macOS 15+ 上，传统菜单栏管理工具（如 Bartender / Ice / Barbee）普遍依赖「屏幕录制」权限，容易触发系统周期性权限确认弹窗；而部分开源替代品已停止维护或仅支持更新的系统版本。

TrayBox **完全不需要屏幕录制权限**，仅凭 macOS 原生「辅助功能」即可自动识别并触发被刘海遮挡的菜单栏图标。

## 核心特点

- **零屏幕录制权限**：不截屏、不录屏，彻底告别 macOS 15 周期性录屏确认弹窗。
- **自动识别被刘海遮挡的图标**：顶栏右侧固定展示 `^N` 隐藏计数，展开后将被遮挡图标置顶高亮。
- **任意数量隐藏图标都能触发**：
  - **带 `>` 箭头的图标**：直接在折叠盒内光标处原地弹出真实原生菜单，无需顶栏空间；
  - **动态弹窗类图标（如 Flutter / Electron / Tauri 应用或控制中心项）**：即使刘海后藏了十几个图标，也能瞬间将目标图标临时移至顶栏右侧点击唤起，用完自动归位。
- **键盘极速搜索**：`⌃⌥T` 呼出后直接打字筛选，方向键选中，`↩` 回车直接触发，`Esc` 清空/关闭。
- **右键实用菜单**：支持「移到顶栏可见区」、「打开应用窗口」。
- **极致轻量 & 已通过 Apple 公证**：纯 Swift 原生编写，Apple Silicon & Intel 通用安装包不到 1 MB，双击零警告直接运行，支持开机自启。

## 下载与安装

### 方式一：直接下载安装包（推荐）

前往 [GitHub Releases](https://github.com/QAQmmttyyy/TrayBox/releases) 下载最新 `TrayBox-v0.2.0-universal.dmg`（已通过 Apple 官方公证并装订票据，支持 Apple Silicon & Intel），拖入 `Applications` 即可直接运行。

### 方式二：源码构建安装

```bash
git clone https://github.com/QAQmmttyyy/TrayBox.git
cd TrayBox
./scripts/build-and-install.sh
```

脚本会编译 Release 版本、生成图标、打包至 `/Applications/TrayBox.app`、使用本机签名证书签名（若无证书则自动 ad-hoc 签名）并自动启动。

> 如需打包 Universal Binary `.dmg` / `.zip`（支持传入 `NOTARY_PROFILE` 自动完成 Apple 公证），可运行：`./scripts/package-release.sh 0.2.0 2`。

## 权限说明（大白话透明版）

<p align="center">
  <img src="docs/permission-explained.png" alt="TrayBox Permission Explained" width="760" />
</p>

首次打开时，如果你还没开启「辅助功能」权限，面板顶部会直接出现引导卡片——点蓝色按钮「前往系统设置开启」，勾选 **TrayBox** 后点「我已开启，刷新」即可：

<p align="center">
  <img src="docs/permission-guide.png" alt="TrayBox In-App Permission Guide" width="360" />
</p>

<details>
<summary>开发者技术细节（可点击展开审计）</summary>

- **权限边界**：仅使用 `AXIsProcessTrusted`（辅助功能），不申请 `CGWindowListCreateImage` 屏幕录制权限，也不使用键盘输入监控权限。
- **图标与菜单读取**：结合 `CGWindowListCopyWindowInfo`（仅读取状态栏窗口元数据位置，不含像素画面）与 `AXUIElement`（`AXExtrasMenuBar`）读取系统项名称与原生菜单树。
- **触发机制**：对有静态菜单的应用通过 `AXPress` 异步触发；对动态弹窗类离屏图标通过 WindowServer 窗口移位与可控鼠标点击事件将其移至可见区触发并自动归位。
- **全局快捷键**：`⌃⌥T` 使用 macOS Carbon `RegisterEventHotKey`，无需输入监控权限。
- **开机自启**：仅在 `~/Library/LaunchAgents/` 写入本应用启动项 plist。

</details>

## 开源协议

[MIT License](LICENSE)
