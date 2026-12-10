# TrayBox

轻量原生 macOS 菜单栏托盘收纳盒——专为刘海屏 Mac 打造，**无需屏幕录制权限**。

## 为什么做 TrayBox？

在 macOS 15+ 上，传统菜单栏管理工具（如 Bartender / Ice / Barbee）普遍依赖「屏幕录制」权限，容易触发系统周期性权限弹窗；而开源工具 Ice 已停止维护，部分新工具只支持更新的系统版本。

TrayBox 仅使用 macOS 原生 **辅助功能（Accessibility）** + **WindowServer 窗口管理**，即可自动发现并触发被刘海遮挡的菜单栏图标。

## 特点

- **零屏幕录制权限**：仅需「辅助功能」权限，无 macOS 15 周期性录屏确认弹窗。
- **自动识别被刘海遮挡的图标**：顶栏右侧固定展示 `^N` 隐藏计数，展开后将被遮挡图标置顶高亮。
- **彻底解决任意数量隐藏图标触发**：
  - 带原生菜单的图标（标注 `>`）：直接在折叠盒内光标处原地弹出真实原生菜单，无需顶栏空间；
  - 动态点击/弹窗类图标（如 Flutter / Electron / Tauri 应用或控制中心项）：即使刘海后隐藏了十几个图标，也能通过 WindowServer 事件瞬间将目标图标临时移至顶栏右侧可见区并点击唤起菜单/弹窗，用完后自动归位。
- **右键实用菜单**：支持「移到顶栏可见区」、「打开应用窗口」。
- **全局快捷键**：`⌃⌥T` 随时呼出面板（基于 Carbon HotKey，无需输入监控权限）。
- **轻量原生**：纯 Swift + SwiftUI + AppKit 编写，低内存占用，支持开机自启。

## 系统要求

- macOS 14.0+（推荐 macOS 15+ 刘海屏 MacBook）
- Xcode Command Line Tools / Swift 6+

## 构建与安装

```bash
git clone https://github.com/QAQmmttyyy/TrayBox.git
cd TrayBox
./scripts/build-and-install.sh
```

脚本会编译 Release 版本、生成图标、打包至 `/Applications/TrayBox.app`、使用本机签名证书签名（若无证书则自动 ad-hoc 签名）并自动启动。

首次使用在「系统设置 → 隐私与安全性 → 辅助功能」中勾选 **TrayBox** 即可完整启用图标识别、原生菜单展开与离屏图标触发。

## 开源协议

[MIT License](LICENSE)
