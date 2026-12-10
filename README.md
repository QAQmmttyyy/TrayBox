# TrayBox

轻量原生 macOS 菜单栏托盘收纳盒——专为刘海屏 Mac 打造，**无需屏幕录制权限**。

<p align="center">
  <img src="docs/preview.png" alt="TrayBox Preview" width="380" />
</p>

## 为什么做 TrayBox？

在 macOS 15+ 上，传统菜单栏管理工具（如 Bartender / Ice / Barbee）普遍依赖「屏幕录制」权限，容易触发系统周期性权限确认弹窗；而部分开源替代品已停止维护或仅支持更新的系统版本。

TrayBox 仅使用 macOS 原生 **辅助功能（Accessibility）** + **WindowServer 窗口管理**，即可自动发现并触发被刘海遮挡的菜单栏图标。

## 核心特点

- **零屏幕录制权限**：仅需「辅助功能」权限，无 macOS 15 周期性录屏确认弹窗。
- **自动识别被刘海遮挡的图标**：顶栏右侧固定展示 `^N` 隐藏计数，展开后将被遮挡图标置顶高亮。
- **彻底解决任意数量隐藏图标触发**：
  - **带原生菜单的图标（标注 `>`）**：直接在折叠盒内光标处原地弹出真实原生菜单，无需顶栏空间；
  - **动态点击/弹窗类图标（如 Flutter / Electron / Tauri 应用或控制中心项）**：即使刘海后隐藏了十几个图标，也能通过 WindowServer 事件瞬间将目标图标临时移至顶栏右侧可见区并点击唤起菜单/弹窗，用完后自动归位。
- **键盘极速搜索与触发**：`⌃⌥T` 呼出面板后直接打字过滤（支持 `↑/↓/←/→` 移动、`↩` 回车直接触发、`Esc` 清空/关闭）。
- **右键实用菜单**：支持「移到顶栏可见区」、「打开应用窗口」。
- **极致轻量**：纯 Swift + SwiftUI + AppKit 编写，Universal Binary（支持 Apple Silicon & Intel）安装包不到 1 MB，支持开机自启。

## 下载与安装

### 方式一：直接下载安装包（推荐）

前往 [GitHub Releases](https://github.com/QAQmmttyyy/TrayBox/releases) 下载最新 `TrayBox-v0.2.0-universal.dmg`（支持 Apple Silicon & Intel），拖入 `Applications` 即可。

> 注：未经过 Apple 公证前，首次打开如遇系统提示，可在「系统设置 → 隐私与安全性」点击「仍要打开」，或执行 `xattr -cr /Applications/TrayBox.app`。

### 方式二：源码构建安装

```bash
git clone https://github.com/QAQmmttyyy/TrayBox.git
cd TrayBox
./scripts/build-and-install.sh
```

脚本会编译 Release 版本、生成图标、打包至 `/Applications/TrayBox.app`、使用本机签名证书签名（若无证书则自动 ad-hoc 签名）并自动启动。

> 打包 Universal Binary `.dmg` / `.zip` 可运行 `./scripts/package-release.sh 0.2.0 2`。

## 权限说明（透明清单）

TrayBox **仅申请一项系统权限：「辅助功能（Accessibility）」**，不申请「屏幕录制」「输入监控」「完全磁盘访问」等权限，也不做任何联网上报。

未授权时，面板顶部会直接显示引导入口，点击「前往系统设置开启」即可一键直达系统设置对应页面：

<p align="center">
  <img src="docs/permission-guide.png" alt="TrayBox Permission Guide" width="380" />
</p>

### 「辅助功能」权限具体用于什么？

| 用途 | 对应功能 | 未授权时的表现 |
| --- | --- | --- |
| 读取各应用 `AXExtrasMenuBar` 结构 | 逐项识别系统控制中心图标（Wi-Fi、电池、时钟等）及原生下拉菜单项（带 `>` 标识），实现点击卡片原地弹菜单 | 仅能列出第三方应用图标，系统控制中心项合并折叠为数量提示，无法原地弹出子菜单 |
| 发送 `AXPress` 与可控 `CGEvent` 点击/移位事件 | 点击菜单项执行动作；在用户主动点击动态弹窗类隐藏图标时，将其临时移至顶栏右侧点击唤起并在用完后归位 | 仅在用户点击卡片时触发；不监听键盘输入，也不会在后台主动操作其他应用 |

> 注：全局快捷键 `⌃⌥T` 使用 macOS Carbon `RegisterEventHotKey`，无需「输入监控」权限；「开机自启」仅在 `~/Library/LaunchAgents/` 写入本应用启动项 plist。

## 开源协议

[MIT License](LICENSE)
