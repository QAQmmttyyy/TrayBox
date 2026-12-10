import SwiftUI
import AppKit

final class TrayViewModel: ObservableObject {
    @Published var scanResult = TrayScanResult(items: [], isAccessibilityTrusted: AXIsProcessTrusted())
    @Published var launchAtLogin: Bool = LaunchAtLogin.isEnabled
    @Published var showSystemItems: Bool = false

    func refresh() {
        scanResult = TrayScanner.shared.scan()
        launchAtLogin = LaunchAtLogin.isEnabled
    }

    func toggleLaunchAtLogin(_ enabled: Bool) {
        LaunchAtLogin.setEnabled(enabled)
        launchAtLogin = LaunchAtLogin.isEnabled
    }
}

struct TrayPopoverView: View {
    @ObservedObject var viewModel: TrayViewModel
    let onTriggerItem: (TrayItem) -> Void
    let onActivateApp: (TrayItem) -> Void
    let onRequestAccessibility: () -> Void
    let onQuit: () -> Void

    private let columns = [
        GridItem(.flexible(minimum: 120), spacing: 8),
        GridItem(.flexible(minimum: 120), spacing: 8)
    ]

    private var estimatedScrollHeight: CGFloat {
        var h: CGFloat = 24 // top + bottom padding
        if !viewModel.scanResult.isAccessibilityTrusted {
            h += 108
        }
        // Hidden section
        let hiddenRows = max(1, (viewModel.scanResult.hiddenItems.count + 1) / 2)
        h += 28 + CGFloat(hiddenRows) * 48
        // Visible third-party section
        let visibleRows = max(1, (viewModel.scanResult.visibleThirdPartyItems.count + 1) / 2)
        h += 42 + CGFloat(visibleRows) * 48
        // System section
        if !viewModel.scanResult.visibleSystemItems.isEmpty {
            h += 34
            if viewModel.showSystemItems {
                let sysRows = max(1, (viewModel.scanResult.visibleSystemItems.count + 1) / 2)
                h += 8 + CGFloat(sysRows) * 48
            }
        }
        return min(max(h, 220), 500)
    }

    var body: some View {
        VStack(spacing: 0) {
            headerView
            Divider()

            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    if !viewModel.scanResult.isAccessibilityTrusted {
                        accessibilityBanner
                    }

                    hiddenSection
                    visibleThirdPartySection

                    if !viewModel.scanResult.visibleSystemItems.isEmpty {
                        systemItemsSection
                    }
                }
                .padding(12)
            }
            .frame(height: estimatedScrollHeight)

            Divider()
            footerView
        }
        .frame(width: 344)
    }

    // MARK: - Subviews

    private var headerView: some View {
        HStack(spacing: 8) {
            Image(systemName: "tray.full.fill")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(.secondary)

            Text("托盘收纳盒")
                .font(.system(size: 13, weight: .semibold))

            Text("⌃⌥T")
                .font(.system(size: 10, weight: .medium, design: .rounded))
                .foregroundStyle(.tertiary)
                .padding(.horizontal, 5)
                .padding(.vertical, 1.5)
                .background(
                    RoundedRectangle(cornerRadius: 4, style: .continuous)
                        .fill(Color.primary.opacity(0.06))
                )

            Spacer()

            let hiddenCount = viewModel.scanResult.hiddenItems.count
            let totalCount = viewModel.scanResult.items.count
            Text(hiddenCount > 0 ? "隐藏 \(hiddenCount) · 共 \(totalCount)" : "全部可见 · 共 \(totalCount)")
                .font(.system(size: 11))
                .foregroundStyle(hiddenCount > 0 ? Color.orange : Color.secondary)

            Button {
                viewModel.refresh()
            } label: {
                Image(systemName: "arrow.clockwise")
                    .font(.system(size: 11, weight: .medium))
            }
            .buttonStyle(.borderless)
            .help("刷新托盘列表")
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
    }

    private var accessibilityBanner: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .top, spacing: 8) {
                Image(systemName: "hand.raised.circle.fill")
                    .font(.system(size: 16))
                    .foregroundStyle(.orange)
                VStack(alignment: .leading, spacing: 2) {
                    Text("需要开启「辅助功能」权限")
                        .font(.system(size: 12, weight: .semibold))
                    Text("仅用于读取托盘项并替你点击触发原生菜单，不需要屏幕录制权限。")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }

            HStack(spacing: 8) {
                Button("前往系统设置开启") {
                    onRequestAccessibility()
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.small)

                Button("我已开启，刷新") {
                    viewModel.refresh()
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
            }
        }
        .padding(10)
        .background(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(Color.orange.opacity(0.10))
                .overlay(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .strokeBorder(Color.orange.opacity(0.28), lineWidth: 1)
                )
        )
    }

    private var hiddenSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            let hidden = viewModel.scanResult.hiddenItems
            HStack(spacing: 6) {
                Circle()
                    .fill(hidden.isEmpty ? Color.green : Color.orange)
                    .frame(width: 7, height: 7)
                Text(hidden.isEmpty ? "已隐藏（0）" : "被刘海遮挡 / 已隐藏（\(hidden.count)）")
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(hidden.isEmpty ? .secondary : .primary)
            }

            if hidden.isEmpty {
                Text("当前没有被遮挡的托盘图标。")
                    .font(.system(size: 11.5))
                    .foregroundStyle(.secondary)
                    .padding(.vertical, 4)
            } else {
                LazyVGrid(columns: columns, alignment: .leading, spacing: 8) {
                    ForEach(hidden) { item in
                        TrayItemCard(
                            item: item,
                            highlighted: true,
                            onTap: { onTriggerItem(item) },
                            onActivate: { onActivateApp(item) }
                        )
                    }
                }
            }
        }
    }

    private var visibleThirdPartySection: some View {
        VStack(alignment: .leading, spacing: 8) {
            let items = viewModel.scanResult.visibleThirdPartyItems
            Text("顶栏可见应用（\(items.count)）")
                .font(.system(size: 11.5, weight: .semibold))
                .foregroundStyle(.secondary)

            if items.isEmpty {
                Text("暂无其他第三方应用图标")
                    .font(.system(size: 11.5))
                    .foregroundStyle(.tertiary)
            } else {
                LazyVGrid(columns: columns, alignment: .leading, spacing: 8) {
                    ForEach(items) { item in
                        TrayItemCard(
                            item: item,
                            highlighted: false,
                            onTap: { onTriggerItem(item) },
                            onActivate: { onActivateApp(item) }
                        )
                    }
                }
            }
        }
    }

    private var systemItemsSection: some View {
        let items = viewModel.scanResult.visibleSystemItems
        return DisclosureGroup(isExpanded: $viewModel.showSystemItems) {
            LazyVGrid(columns: columns, alignment: .leading, spacing: 8) {
                ForEach(items) { item in
                    TrayItemCard(
                        item: item,
                        highlighted: false,
                        onTap: { onTriggerItem(item) },
                        onActivate: { onActivateApp(item) }
                    )
                }
            }
            .padding(.top, 6)
        } label: {
            Text("系统图标（\(items.count)）")
                .font(.system(size: 11.5, weight: .semibold))
                .foregroundStyle(.secondary)
        }
    }

    private var footerView: some View {
        HStack {
            Toggle("开机自启", isOn: Binding(
                get: { viewModel.launchAtLogin },
                set: { viewModel.toggleLaunchAtLogin($0) }
            ))
            .toggleStyle(.checkbox)
            .font(.system(size: 11.5))
            .foregroundStyle(.secondary)

            Spacer()

            Button("退出") {
                onQuit()
            }
            .buttonStyle(.borderless)
            .font(.system(size: 11.5))
            .foregroundStyle(.secondary)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
    }
}

private struct TrayItemCard: View {
    let item: TrayItem
    let highlighted: Bool
    let onTap: () -> Void
    let onActivate: () -> Void

    @State private var isHovered = false

    var body: some View {
        Button(action: onTap) {
            HStack(alignment: .center, spacing: 8) {
                Image(nsImage: item.icon)
                    .resizable()
                    .interpolation(.high)
                    .aspectRatio(contentMode: .fit)
                    .frame(width: 24, height: 24)
                    .foregroundStyle(.primary)

                VStack(alignment: .leading, spacing: 2) {
                    HStack(alignment: .firstTextBaseline, spacing: 4) {
                        Text(item.displayName)
                            .font(.system(size: 12, weight: highlighted ? .semibold : .medium))
                            .foregroundStyle(.primary)
                            .multilineTextAlignment(.leading)
                            .fixedSize(horizontal: false, vertical: true)

                        if let badge = item.badgeText, !badge.isEmpty {
                            Text(badge)
                                .font(.system(size: 10, weight: .bold))
                                .foregroundStyle(.white)
                                .padding(.horizontal, 5)
                                .padding(.vertical, 1)
                                .background(Capsule().fill(Color.red.opacity(0.88)))
                        }
                    }

                    if let sub = item.subtitle, !sub.isEmpty {
                        Text(sub)
                            .font(.system(size: 10.5))
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.leading)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }

                Spacer(minLength: 0)
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 7)
            .frame(maxWidth: .infinity, minHeight: 40, alignment: .leading)
            .background(cardBackground)
            .overlay(cardBorder)
        }
        .buttonStyle(.plain)
        .onHover { hovering in
            isHovered = hovering
        }
        .contextMenu {
            Button("触发托盘菜单") {
                onTap()
            }
            if !item.isSystemItem {
                Button("打开应用窗口") {
                    onActivate()
                }
            }
        }
        .help(item.isHidden ? "点击触发「\(item.displayName)」托盘菜单（右键可打开应用）" : "点击触发「\(item.displayName)」托盘菜单")
    }

    private var cardBackground: some View {
        RoundedRectangle(cornerRadius: 8, style: .continuous)
            .fill(
                highlighted
                    ? Color.orange.opacity(isHovered ? 0.22 : 0.13)
                    : Color.primary.opacity(isHovered ? 0.10 : 0.045)
            )
    }

    private var cardBorder: some View {
        RoundedRectangle(cornerRadius: 8, style: .continuous)
            .strokeBorder(
                highlighted
                    ? Color.orange.opacity(isHovered ? 0.55 : 0.30)
                    : Color.primary.opacity(isHovered ? 0.16 : 0.07),
                lineWidth: 1
            )
    }
}
