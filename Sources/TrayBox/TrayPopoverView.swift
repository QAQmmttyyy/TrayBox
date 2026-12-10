import SwiftUI
import AppKit

final class TrayViewModel: ObservableObject {
    @Published var scanResult = TrayScanResult(
        items: [],
        isAccessibilityTrusted: AXIsProcessTrusted(),
        unresolvedSystemCount: 0
    )
    @Published var launchAtLogin: Bool = LaunchAtLogin.isEnabled
    @Published var showSystemItems: Bool = false
    @Published var searchText: String = ""
    @Published var selectedItemID: String?
    @Published var focusSearchNonce: Int = 0

    var trimmedQuery: String {
        searchText.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    var filteredItems: [TrayItem] {
        let q = trimmedQuery.lowercased()
        guard !q.isEmpty else { return [] }
        return scanResult.items.filter { item in
            item.displayName.lowercased().contains(q)
            || (item.subtitle?.lowercased().contains(q) ?? false)
            || (item.badgeText?.lowercased().contains(q) ?? false)
        }
    }

    var navigableItems: [TrayItem] {
        if !trimmedQuery.isEmpty {
            return filteredItems
        }
        return scanResult.hiddenItems
            + scanResult.visibleThirdPartyItems
            + (showSystemItems ? scanResult.visibleSystemItems : [])
    }

    func refresh() {
        scanResult = TrayScanner.shared.scan()
        launchAtLogin = LaunchAtLogin.isEnabled
    }

    func prepareForOpen() {
        searchText = ""
        selectedItemID = nil
        refresh()
        focusSearchNonce += 1
    }

    func toggleLaunchAtLogin(_ enabled: Bool) {
        LaunchAtLogin.setEnabled(enabled)
        launchAtLogin = LaunchAtLogin.isEnabled
    }
}

private enum TrayPalette {
    static func adaptive(light: NSColor, dark: NSColor) -> Color {
        Color(nsColor: NSColor(name: nil) { appearance in
            let isDark = appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            return isDark ? dark : light
        })
    }

    // High-contrast warm amber badge / status colors (WCAG AA+ in both Light & Dark)
    static let warningText = adaptive(
        light: NSColor(srgbRed: 0.60, green: 0.21, blue: 0.04, alpha: 1.0), // #99360A
        dark: NSColor(srgbRed: 0.99, green: 0.76, blue: 0.45, alpha: 1.0)   // #FDC273
    )
    static let warningFill = adaptive(
        light: NSColor(srgbRed: 0.99, green: 0.94, blue: 0.84, alpha: 0.95),
        dark: NSColor(srgbRed: 0.96, green: 0.56, blue: 0.16, alpha: 0.18)
    )
    static let warningBorder = adaptive(
        light: NSColor(srgbRed: 0.85, green: 0.47, blue: 0.08, alpha: 0.35),
        dark: NSColor(srgbRed: 0.98, green: 0.66, blue: 0.28, alpha: 0.38)
    )
    static let warningDot = adaptive(
        light: NSColor(srgbRed: 0.85, green: 0.38, blue: 0.04, alpha: 1.0),
        dark: NSColor(srgbRed: 0.98, green: 0.65, blue: 0.25, alpha: 1.0)
    )

    static let successText = adaptive(
        light: NSColor(srgbRed: 0.08, green: 0.46, blue: 0.22, alpha: 1.0),
        dark: NSColor(srgbRed: 0.52, green: 0.92, blue: 0.66, alpha: 1.0)
    )
    static let successFill = adaptive(
        light: NSColor(srgbRed: 0.87, green: 0.97, blue: 0.90, alpha: 0.95),
        dark: NSColor(srgbRed: 0.18, green: 0.72, blue: 0.38, alpha: 0.18)
    )

    // Clean elevated cards that stay crisp regardless of desktop wallpaper behind popover
    static let panelBackdrop = adaptive(
        light: NSColor(srgbRed: 0.965, green: 0.968, blue: 0.975, alpha: 0.92),
        dark: NSColor(srgbRed: 0.13, green: 0.14, blue: 0.16, alpha: 0.92)
    )
    static let cardFill = adaptive(
        light: NSColor(srgbRed: 1.0, green: 1.0, blue: 1.0, alpha: 0.86),
        dark: NSColor(srgbRed: 1.0, green: 1.0, blue: 1.0, alpha: 0.07)
    )
    static let cardHoverFill = adaptive(
        light: NSColor(srgbRed: 1.0, green: 1.0, blue: 1.0, alpha: 1.0),
        dark: NSColor(srgbRed: 1.0, green: 1.0, blue: 1.0, alpha: 0.13)
    )
    static let cardBorder = adaptive(
        light: NSColor(srgbRed: 0.0, green: 0.0, blue: 0.0, alpha: 0.09),
        dark: NSColor(srgbRed: 1.0, green: 1.0, blue: 1.0, alpha: 0.10)
    )
    static let cardHoverBorder = adaptive(
        light: NSColor(srgbRed: 0.0, green: 0.48, blue: 1.0, alpha: 0.45),
        dark: NSColor(srgbRed: 0.35, green: 0.68, blue: 1.0, alpha: 0.50)
    )

    static let hiddenCardFill = adaptive(
        light: NSColor(srgbRed: 1.0, green: 0.97, blue: 0.92, alpha: 0.95),
        dark: NSColor(srgbRed: 0.95, green: 0.56, blue: 0.18, alpha: 0.14)
    )
    static let hiddenCardHoverFill = adaptive(
        light: NSColor(srgbRed: 1.0, green: 0.94, blue: 0.85, alpha: 1.0),
        dark: NSColor(srgbRed: 0.95, green: 0.56, blue: 0.18, alpha: 0.24)
    )
    static let hiddenCardBorder = adaptive(
        light: NSColor(srgbRed: 0.85, green: 0.46, blue: 0.08, alpha: 0.32),
        dark: NSColor(srgbRed: 0.98, green: 0.65, blue: 0.28, alpha: 0.35)
    )
    static let hiddenCardHoverBorder = adaptive(
        light: NSColor(srgbRed: 0.82, green: 0.40, blue: 0.04, alpha: 0.65),
        dark: NSColor(srgbRed: 0.99, green: 0.72, blue: 0.35, alpha: 0.68)
    )
    static let selectedBorder = adaptive(
        light: NSColor(srgbRed: 0.0, green: 0.45, blue: 0.98, alpha: 0.85),
        dark: NSColor(srgbRed: 0.36, green: 0.70, blue: 1.0, alpha: 0.88)
    )
    static let searchFieldFill = adaptive(
        light: NSColor(srgbRed: 1.0, green: 1.0, blue: 1.0, alpha: 0.88),
        dark: NSColor(srgbRed: 1.0, green: 1.0, blue: 1.0, alpha: 0.08)
    )
}

struct TrayPopoverView: View {
    @ObservedObject var viewModel: TrayViewModel
    let onTriggerItem: (TrayItem) -> Void
    let onActivateApp: (TrayItem) -> Void
    let onPinToVisible: (TrayItem) -> Void
    let onRequestAccessibility: () -> Void
    let onClosePopover: () -> Void
    let onQuit: () -> Void

    @FocusState private var isSearchFocused: Bool
    @State private var isRefreshHovered = false
    @State private var isSystemHeaderHovered = false
    @State private var isQuitHovered = false

    private let columns = [
        GridItem(.flexible(minimum: 120), spacing: 8),
        GridItem(.flexible(minimum: 120), spacing: 8)
    ]

    private var estimatedScrollHeight: CGFloat {
        if !viewModel.trimmedQuery.isEmpty {
            let matchRows = max(1, (viewModel.filteredItems.count + 1) / 2)
            return min(max(CGFloat(matchRows) * 54 + 54, 150), 520)
        }

        var h: CGFloat = 24
        if !viewModel.scanResult.isAccessibilityTrusted {
            h += 116
        }
        let hiddenRows = max(1, (viewModel.scanResult.hiddenItems.count + 1) / 2)
        h += 28 + CGFloat(hiddenRows) * 50

        let visibleRows = max(1, (viewModel.scanResult.visibleThirdPartyItems.count + 1) / 2)
        h += 42 + CGFloat(visibleRows) * 50

        if viewModel.scanResult.totalSystemCount > 0 {
            h += 38
            if viewModel.showSystemItems {
                let sysRows = (viewModel.scanResult.visibleSystemItems.count + 1) / 2
                if sysRows > 0 {
                    h += 8 + CGFloat(sysRows) * 50
                }
                if viewModel.scanResult.unresolvedSystemCount > 0 {
                    h += 72
                }
            }
        }
        return min(max(h, 220), 600)
    }

    private var activeSelectedID: String? {
        if let id = viewModel.selectedItemID,
           viewModel.navigableItems.contains(where: { $0.id == id }) {
            return id
        }
        if !viewModel.trimmedQuery.isEmpty {
            return viewModel.filteredItems.first?.id
        }
        return nil
    }

    var body: some View {
        VStack(spacing: 0) {
            headerView
            searchBarView
            Divider()

            ScrollViewReader { proxy in
                ScrollView {
                    VStack(alignment: .leading, spacing: 14) {
                        if !viewModel.trimmedQuery.isEmpty {
                            searchResultsSection
                        } else {
                            if !viewModel.scanResult.isAccessibilityTrusted {
                                accessibilityBanner
                            }

                            hiddenSection
                            visibleThirdPartySection

                            if viewModel.scanResult.totalSystemCount > 0 {
                                systemItemsSection
                            }
                        }

                        Color.clear
                            .frame(height: 1)
                            .id("trayBottomAnchor")
                    }
                    .padding(12)
                }
                .frame(height: estimatedScrollHeight)
                .onChange(of: viewModel.showSystemItems) { _, expanded in
                    if expanded {
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) {
                            withAnimation(.easeOut(duration: 0.18)) {
                                proxy.scrollTo("trayBottomAnchor", anchor: .bottom)
                            }
                        }
                    }
                }
                .onChange(of: viewModel.selectedItemID) { _, newID in
                    if let newID {
                        withAnimation(.easeOut(duration: 0.12)) {
                            proxy.scrollTo(newID, anchor: .center)
                        }
                    }
                }
            }

            Divider()
            footerView
        }
        .frame(width: 356)
        .background(TrayPalette.panelBackdrop)
        .onAppear {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) {
                isSearchFocused = true
            }
        }
        .onChange(of: viewModel.focusSearchNonce) { _, _ in
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) {
                isSearchFocused = true
            }
        }
        .onChange(of: viewModel.searchText) { _, newValue in
            if newValue.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                viewModel.selectedItemID = nil
            } else {
                viewModel.selectedItemID = viewModel.filteredItems.first?.id
            }
        }
        .onKeyPress(.downArrow) {
            moveSelection(delta: 2)
            return .handled
        }
        .onKeyPress(.upArrow) {
            moveSelection(delta: -2)
            return .handled
        }
        .onKeyPress(.rightArrow) {
            moveSelection(delta: 1)
            return .handled
        }
        .onKeyPress(.leftArrow) {
            moveSelection(delta: -1)
            return .handled
        }
        .onKeyPress(.escape) {
            if !viewModel.searchText.isEmpty {
                viewModel.searchText = ""
                return .handled
            }
            onClosePopover()
            return .handled
        }
    }

    private func moveSelection(delta: Int) {
        let items = viewModel.navigableItems
        guard !items.isEmpty else { return }
        guard let currentID = activeSelectedID,
              let idx = items.firstIndex(where: { $0.id == currentID }) else {
            viewModel.selectedItemID = delta >= 0 ? items.first?.id : items.last?.id
            return
        }
        let nextIdx = min(max(idx + delta, 0), items.count - 1)
        viewModel.selectedItemID = items[nextIdx].id
    }

    private func triggerSelectedItem() {
        let items = viewModel.navigableItems
        if let id = activeSelectedID, let match = items.first(where: { $0.id == id }) {
            onTriggerItem(match)
        } else if let first = items.first, !viewModel.trimmedQuery.isEmpty {
            onTriggerItem(first)
        }
    }

    // MARK: - Subviews

    private var headerView: some View {
        HStack(spacing: 8) {
            Image(systemName: "tray.full.fill")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(.primary)

            Text("托盘收纳盒")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(.primary)

            Text("⌃⌥T")
                .font(.system(size: 10, weight: .medium, design: .rounded))
                .foregroundStyle(.secondary)
                .padding(.horizontal, 5)
                .padding(.vertical, 2)
                .background(
                    RoundedRectangle(cornerRadius: 4, style: .continuous)
                        .fill(Color.primary.opacity(0.07))
                )

            Spacer()

            let hiddenCount = viewModel.scanResult.hiddenItems.count
            let totalCount = viewModel.scanResult.totalDisplayCount

            HStack(spacing: 5) {
                if hiddenCount > 0 {
                    Text("隐藏 \(hiddenCount)")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(TrayPalette.warningText)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(
                            Capsule()
                                .fill(TrayPalette.warningFill)
                                .overlay(Capsule().strokeBorder(TrayPalette.warningBorder, lineWidth: 0.8))
                        )
                } else {
                    Text("全部可见")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(TrayPalette.successText)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(Capsule().fill(TrayPalette.successFill))
                }

                Text("共 \(totalCount)")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(.secondary)
            }

            Button {
                viewModel.refresh()
            } label: {
                Image(systemName: "arrow.clockwise")
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(.primary.opacity(0.8))
                    .frame(width: 24, height: 24)
                    .background(
                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .fill(isRefreshHovered ? Color.primary.opacity(0.09) : Color.clear)
                    )
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .onHover { isRefreshHovered = $0 }
            .help("刷新托盘列表")
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
    }

    private var searchBarView: some View {
        HStack(spacing: 6) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 11.5, weight: .medium))
                .foregroundStyle(.secondary)

            TextField("快速搜索托盘应用… (回车触发)", text: $viewModel.searchText)
                .textFieldStyle(.plain)
                .font(.system(size: 12))
                .focused($isSearchFocused)
                .onSubmit {
                    triggerSelectedItem()
                }

            if !viewModel.searchText.isEmpty {
                Button {
                    viewModel.searchText = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 9)
        .padding(.vertical, 6)
        .background(
            RoundedRectangle(cornerRadius: 7, style: .continuous)
                .fill(TrayPalette.searchFieldFill)
                .overlay(
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .strokeBorder(TrayPalette.cardBorder, lineWidth: 1)
                )
        )
        .padding(.horizontal, 12)
        .padding(.bottom, 8)
    }

    private var searchResultsSection: some View {
        let matches = viewModel.filteredItems
        return VStack(alignment: .leading, spacing: 8) {
            Text("搜索结果（\(matches.count)）")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(.secondary)

            if matches.isEmpty {
                Text("未找到匹配的托盘图标")
                    .font(.system(size: 11.5))
                    .foregroundStyle(.secondary)
                    .padding(.vertical, 6)
            } else {
                LazyVGrid(columns: columns, alignment: .leading, spacing: 8) {
                    ForEach(matches) { item in
                        TrayItemCard(
                            item: item,
                            highlighted: item.isHidden,
                            selected: activeSelectedID == item.id,
                            onTap: { onTriggerItem(item) },
                            onActivate: { onActivateApp(item) },
                            onPinToVisible: item.isHidden && !item.isSystemItem ? { onPinToVisible(item) } : nil
                        )
                        .id(item.id)
                    }
                }
            }
        }
    }

    private var accessibilityBanner: some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack(alignment: .top, spacing: 8) {
                Image(systemName: "hand.raised.circle.fill")
                    .font(.system(size: 16))
                    .foregroundStyle(TrayPalette.warningDot)
                VStack(alignment: .leading, spacing: 3) {
                    Text("需要开启「辅助功能」权限")
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundStyle(.primary)
                    Text("仅用于识别系统图标明细并点击触发原生菜单，完全不需要屏幕录制权限。")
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
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .fill(TrayPalette.warningFill)
                .overlay(
                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                        .strokeBorder(TrayPalette.warningBorder, lineWidth: 1)
                )
        )
    }

    private var hiddenSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            let hidden = viewModel.scanResult.hiddenItems
            HStack(spacing: 6) {
                Circle()
                    .fill(hidden.isEmpty ? TrayPalette.successText : TrayPalette.warningDot)
                    .frame(width: 7, height: 7)
                Text(hidden.isEmpty ? "已隐藏（0）" : "被刘海遮挡 / 已隐藏（\(hidden.count)）")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(.primary)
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
                            selected: activeSelectedID == item.id,
                            onTap: { onTriggerItem(item) },
                            onActivate: { onActivateApp(item) },
                            onPinToVisible: { onPinToVisible(item) }
                        )
                        .id(item.id)
                    }
                }
            }
        }
    }

    private var visibleThirdPartySection: some View {
        VStack(alignment: .leading, spacing: 8) {
            let items = viewModel.scanResult.visibleThirdPartyItems
            Text("顶栏可见应用（\(items.count)）")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(.secondary)

            if items.isEmpty {
                Text("暂无其他第三方应用图标")
                    .font(.system(size: 11.5))
                    .foregroundStyle(.secondary)
            } else {
                LazyVGrid(columns: columns, alignment: .leading, spacing: 8) {
                    ForEach(items) { item in
                        TrayItemCard(
                            item: item,
                            highlighted: false,
                            selected: activeSelectedID == item.id,
                            onTap: { onTriggerItem(item) },
                            onActivate: { onActivateApp(item) },
                            onPinToVisible: nil
                        )
                        .id(item.id)
                    }
                }
            }
        }
    }

    private var systemItemsSection: some View {
        let items = viewModel.scanResult.visibleSystemItems
        let unresolved = viewModel.scanResult.unresolvedSystemCount
        let totalSys = viewModel.scanResult.totalSystemCount

        return VStack(alignment: .leading, spacing: 8) {
            // Full-row clickable collapsible header (click anywhere on icon, text, or row)
            Button {
                withAnimation(.easeInOut(duration: 0.16)) {
                    viewModel.showSystemItems.toggle()
                }
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: "chevron.right")
                        .font(.system(size: 10.5, weight: .semibold))
                        .foregroundStyle(.secondary)
                        .rotationEffect(.degrees(viewModel.showSystemItems ? 90 : 0))
                        .frame(width: 14)

                    Text("系统图标（\(totalSys)）")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(.primary.opacity(0.85))

                    Spacer()

                    Text(viewModel.showSystemItems ? "收起" : "展开")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 6)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .fill(isSystemHeaderHovered ? Color.primary.opacity(0.07) : Color.primary.opacity(0.03))
                )
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .onHover { isSystemHeaderHovered = $0 }

            if viewModel.showSystemItems {
                if !items.isEmpty {
                    LazyVGrid(columns: columns, alignment: .leading, spacing: 8) {
                        ForEach(items) { item in
                            TrayItemCard(
                                item: item,
                                highlighted: false,
                                selected: activeSelectedID == item.id,
                                onTap: { onTriggerItem(item) },
                                onActivate: { onActivateApp(item) },
                                onPinToVisible: nil
                            )
                            .id(item.id)
                        }
                    }
                }

                if unresolved > 0 {
                    HStack(alignment: .top, spacing: 7) {
                        Image(systemName: "info.circle")
                            .font(.system(size: 12))
                            .foregroundStyle(.secondary)
                            .padding(.top, 1)
                        Text("另有 \(unresolved) 个系统控制中心项（Wi-Fi、电池、时钟、播放中等），开启「辅助功能」权限后将逐项识别显示并可直接点击触发。")
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .padding(9)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .fill(Color.primary.opacity(0.04))
                    )
                }
            }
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
            .foregroundStyle(.primary.opacity(0.85))

            Spacer()

            Button {
                onQuit()
            } label: {
                Text("退出")
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(
                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .fill(isQuitHovered ? Color.primary.opacity(0.08) : Color.clear)
                    )
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .onHover { isQuitHovered = $0 }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
    }
}

private struct TrayItemCard: View {
    let item: TrayItem
    let highlighted: Bool
    var selected: Bool = false
    let onTap: () -> Void
    let onActivate: () -> Void
    let onPinToVisible: (() -> Void)?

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
                                .background(Capsule().fill(Color.red.opacity(0.90)))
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

                if item.hasInlineMenu {
                    Image(systemName: "chevron.right")
                        .font(.system(size: 9.5, weight: .semibold))
                        .foregroundStyle(.secondary.opacity(0.65))
                }
            }
            .padding(.horizontal, 9)
            .padding(.vertical, 8)
            .frame(maxWidth: .infinity, minHeight: 42, alignment: .leading)
            .background(cardBackground)
            .overlay(cardBorder)
            .contentShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        }
        .buttonStyle(.plain)
        .onHover { hovering in
            isHovered = hovering
        }
        .contextMenu {
            Button("触发托盘菜单") {
                onTap()
            }
            if let pin = onPinToVisible, item.isHidden && !item.isSystemItem {
                Button("移到顶栏可见区") {
                    pin()
                }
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
                    ? (isHovered ? TrayPalette.hiddenCardHoverFill : TrayPalette.hiddenCardFill)
                    : (isHovered ? TrayPalette.cardHoverFill : TrayPalette.cardFill)
            )
    }

    private var cardBorder: some View {
        RoundedRectangle(cornerRadius: 8, style: .continuous)
            .strokeBorder(
                selected
                    ? TrayPalette.selectedBorder
                    : (highlighted
                        ? (isHovered ? TrayPalette.hiddenCardHoverBorder : TrayPalette.hiddenCardBorder)
                        : (isHovered ? TrayPalette.cardHoverBorder : TrayPalette.cardBorder)),
                lineWidth: selected ? 1.6 : 1
            )
    }
}
