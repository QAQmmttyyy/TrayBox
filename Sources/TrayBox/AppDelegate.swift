import Cocoa
import SwiftUI
import ApplicationServices
import Carbon

final class AppDelegate: NSObject, NSApplicationDelegate, NSPopoverDelegate {
    private var statusItem: NSStatusItem!
    private var popover: NSPopover!
    private let viewModel = TrayViewModel()
    private var badgeTimer: Timer?
    private var eventMonitor: Any?
    private var hotKeyRef: EventHotKeyRef?
    private var hotKeyHandlerRef: EventHandlerRef?
    private var restoreTeleportTimer: Timer?
    private var pendingReturnContext: TrayScanner.TeleportReturnContext?
    private var activeInlineMenu: NSMenu?

    private static weak var sharedInstance: AppDelegate?

    func applicationDidFinishLaunching(_ notification: Notification) {
        // Prevent duplicate instances
        if let bundleID = Bundle.main.bundleIdentifier {
            let others = NSRunningApplication.runningApplications(withBundleIdentifier: bundleID)
                .filter { $0.processIdentifier != ProcessInfo.processInfo.processIdentifier }
            if !others.isEmpty {
                NSApp.terminate(nil)
                return
            }
        }

        Self.sharedInstance = self
        NSApp.setActivationPolicy(.accessory)
        setupStatusItem()
        setupPopover()
        registerGlobalHotKey()
        updateBadge()

        // Lightweight periodic check for hidden count badge
        badgeTimer = Timer.scheduledTimer(withTimeInterval: 2.5, repeats: true) { [weak self] _ in
            self?.updateBadge()
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        badgeTimer?.invalidate()
        restoreTeleportTimer?.invalidate()
        if let ctx = pendingReturnContext {
            pendingReturnContext = nil
            TrayScanner.shared.restoreTeleportedItem(ctx)
        }
        removeOutsideClickMonitor()
        unregisterGlobalHotKey()
    }

    // MARK: - Setup

    private let statusItemAutosaveName = "TrayBoxMainStatusItem"
    private var statusItemPosKey: String { "NSStatusItem Preferred Position \(statusItemAutosaveName)" }

    private func setupStatusItem() {
        if UserDefaults.standard.object(forKey: statusItemPosKey) == nil {
            // Place near the right side (next to Wi-Fi / Control Center) so TrayBox itself never hides behind the notch
            UserDefaults.standard.set(200.0, forKey: statusItemPosKey)
        }

        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        statusItem.autosaveName = statusItemAutosaveName

        if let button = statusItem.button {
            button.target = self
            button.action = #selector(handleStatusButtonClick(_:))
            button.sendAction(on: [.leftMouseUp, .rightMouseUp])
            button.imagePosition = .imageLeading
            applyStatusButtonAppearance(hiddenCount: 0)
        }
    }

    private func setupPopover() {
        let contentView = TrayPopoverView(
            viewModel: viewModel,
            onTriggerItem: { [weak self] item in
                self?.triggerItem(item)
            },
            onActivateApp: { [weak self] item in
                self?.activateItemApp(item)
            },
            onPinToVisible: { [weak self] item in
                self?.pinItemToVisibleBar(item)
            },
            onRequestAccessibility: { [weak self] in
                self?.openAccessibilitySettings()
            },
            onClosePopover: { [weak self] in
                self?.closePopover()
            },
            onQuit: {
                NSApp.terminate(nil)
            }
        )

        let hosting = NSHostingController(rootView: contentView)
        hosting.sizingOptions = .preferredContentSize
        popover = NSPopover()
        popover.behavior = .transient
        popover.animates = true
        popover.contentViewController = hosting
        popover.delegate = self
    }

    // MARK: - Status Item Actions

    @objc private func handleStatusButtonClick(_ sender: NSStatusBarButton) {
        guard let event = NSApp.currentEvent else {
            togglePopover(sender)
            return
        }

        if event.type == .rightMouseUp || event.modifierFlags.contains(.control) {
            closePopover()
            showContextMenu(from: sender)
        } else {
            togglePopover(sender)
        }
    }

    private func togglePopover(_ sender: NSStatusBarButton) {
        if popover.isShown {
            closePopover()
        } else {
            viewModel.prepareForOpen()
            applyStatusButtonAppearance(hiddenCount: viewModel.scanResult.hiddenItems.count)
            NSApp.activate(ignoringOtherApps: true)
            popover.show(relativeTo: sender.bounds, of: sender, preferredEdge: .minY)
            popover.contentViewController?.view.window?.makeKey()
            installOutsideClickMonitor()
        }
    }

    private func closePopover() {
        if popover.isShown {
            popover.performClose(nil)
        }
        removeOutsideClickMonitor()
    }

    func popoverDidClose(_ notification: Notification) {
        removeOutsideClickMonitor()
    }

    private func showContextMenu(from button: NSStatusBarButton) {
        let menu = NSMenu()

        let refreshItem = NSMenuItem(title: "刷新状态", action: #selector(menuRefresh), keyEquivalent: "r")
        refreshItem.target = self
        menu.addItem(refreshItem)

        let loginItem = NSMenuItem(title: "开机自启", action: #selector(menuToggleLaunchAtLogin), keyEquivalent: "")
        loginItem.target = self
        loginItem.state = LaunchAtLogin.isEnabled ? .on : .off
        menu.addItem(loginItem)

        let axItem = NSMenuItem(title: "辅助功能权限设置…", action: #selector(menuOpenAccessibility), keyEquivalent: "")
        axItem.target = self
        menu.addItem(axItem)

        menu.addItem(.separator())

        let quitItem = NSMenuItem(title: "退出 TrayBox", action: #selector(menuQuit), keyEquivalent: "q")
        quitItem.target = self
        menu.addItem(quitItem)

        statusItem.menu = menu
        button.performClick(nil)
        statusItem.menu = nil
    }

    @objc private func menuRefresh() {
        updateBadge()
    }

    @objc private func menuToggleLaunchAtLogin() {
        LaunchAtLogin.setEnabled(!LaunchAtLogin.isEnabled)
        viewModel.launchAtLogin = LaunchAtLogin.isEnabled
    }

    @objc private func menuOpenAccessibility() {
        openAccessibilitySettings()
    }

    @objc private func menuQuit() {
        NSApp.terminate(nil)
    }

    // MARK: - Trigger & Permission

    private func triggerItem(_ item: TrayItem) {
        // Path 1: App exposes a real native AXMenu (e.g. Chatfly, 有道云笔记, better-screenshot).
        // Show its real menu directly right here inside TrayBox — works 100% even when hidden behind the notch!
        let inlineEntries = TrayScanner.shared.inlineMenuEntries(for: item)
        if !inlineEntries.isEmpty {
            showInlineMenu(entries: inlineEntries, title: item.displayName)
            return
        }

        // Path 2: Dynamic mouseDown: tray app (e.g. fresh Tauri/Electron apps, FlClash, Lark, 搜狗输入法, Control Center).
        closePopover()

        DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { [weak self] in
            guard let self else { return }

            if let live = TrayScanner.shared.liveStatusWindow(for: item), live.isOnScreen {
                TrayScanner.shared.clickVisibleStatusItem(
                    windowID: live.windowID,
                    pid: item.pid,
                    frame: live.frame,
                    restoreCursor: false
                )
                return
            }

            // Item is hidden behind the notch (even if 20+ icons are hidden!).
            // Teleport it directly to the visible right side of the menu bar, click it, then restore its original slot.
            self.teleportClickAndRestore(item: item)
        }
    }

    private func pinItemToVisibleBar(_ item: TrayItem) {
        TrayScanner.shared.teleportToVisibleRight(item: item) { [weak self] _, _ in
            self?.viewModel.refresh()
            self?.updateBadge()
        }
    }

    private func showInlineMenu(entries: [TrayMenuEntry], title: String) {
        // Pause outside-click monitor while native NSMenu is tracking
        removeOutsideClickMonitor()
        let menu = buildNSMenu(from: entries, headerTitle: title)
        activeInlineMenu = menu
        let mouseLoc = NSEvent.mouseLocation
        menu.popUp(positioning: nil, at: mouseLoc, in: nil)
        activeInlineMenu = nil
        if popover.isShown {
            installOutsideClickMonitor()
        }
    }

    private func buildNSMenu(from entries: [TrayMenuEntry], headerTitle: String? = nil) -> NSMenu {
        let menu = NSMenu()
        menu.autoenablesItems = false

        if let header = headerTitle {
            let headerItem = NSMenuItem(title: header, action: nil, keyEquivalent: "")
            headerItem.isEnabled = false
            menu.addItem(headerItem)
            menu.addItem(.separator())
        }

        for entry in entries {
            if entry.isSeparator {
                menu.addItem(.separator())
                continue
            }

            let menuItem = NSMenuItem(
                title: entry.title,
                action: entry.children.isEmpty ? #selector(handleInlineMenuAction(_:)) : nil,
                keyEquivalent: ""
            )
            menuItem.target = self
            menuItem.isEnabled = entry.isEnabled
            menuItem.representedObject = entry.axElement
            if let mark = entry.markChar, !mark.isEmpty {
                menuItem.state = .on
            }
            if !entry.children.isEmpty {
                menuItem.submenu = buildNSMenu(from: entry.children)
            }
            menu.addItem(menuItem)
        }
        return menu
    }

    @objc private func handleInlineMenuAction(_ sender: NSMenuItem) {
        guard let axObj = sender.representedObject else { return }
        let element = axObj as! AXUIElement
        closePopover()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.04) {
            TrayScanner.shared.performAXPressAsync(element)
        }
    }

    private func teleportClickAndRestore(item: TrayItem) {
        // Restore any previously teleported item first
        if let prev = pendingReturnContext {
            restoreTeleportTimer?.invalidate()
            restoreTeleportTimer = nil
            pendingReturnContext = nil
            TrayScanner.shared.restoreTeleportedItem(prev)
        }

        let baselineWindows = TrayScanner.shared.onScreenPopupWindowIDs(for: item.pid)

        TrayScanner.shared.teleportToVisibleRight(item: item) { [weak self] returnCtx, latest in
            guard let self else { return }
            guard let win = latest, win.isOnScreen else {
                // Rare non-movable hidden item fallback: bring app window forward
                TrayScanner.shared.activateApp(for: item)
                return
            }

            self.pendingReturnContext = returnCtx
            TrayScanner.shared.clickVisibleStatusItem(
                windowID: win.windowID,
                pid: item.pid,
                frame: win.frame,
                restoreCursor: false
            )
            self.scheduleTeleportRestore(watchingPID: item.pid, baselineWindows: baselineWindows)
        }
    }

    private func scheduleTeleportRestore(watchingPID pid: pid_t, baselineWindows: Set<CGWindowID>) {
        restoreTeleportTimer?.invalidate()
        let start = Date()
        var sawPopup = false

        restoreTeleportTimer = Timer.scheduledTimer(withTimeInterval: 0.25, repeats: true) { [weak self] timer in
            guard let self else {
                timer.invalidate()
                return
            }
            let elapsed = Date().timeIntervalSince(start)
            let popupOpen = TrayScanner.shared.hasVisiblePopupOrMenu(for: pid, baselineWindowIDs: baselineWindows)
            if popupOpen {
                sawPopup = true
            }
            let shouldRestore = (sawPopup && !popupOpen) || (!sawPopup && elapsed >= 1.2) || elapsed >= 15.0
            if shouldRestore {
                timer.invalidate()
                self.restoreTeleportTimer = nil
                if let ctx = self.pendingReturnContext {
                    self.pendingReturnContext = nil
                    TrayScanner.shared.restoreTeleportedItem(ctx) { [weak self] in
                        self?.updateBadge()
                    }
                }
            }
        }
    }

    private func activateItemApp(_ item: TrayItem) {
        closePopover()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) {
            TrayScanner.shared.activateApp(for: item)
        }
    }

    private func openAccessibilitySettings() {
        closePopover()
        let opts = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
        _ = AXIsProcessTrustedWithOptions(opts)
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
            NSWorkspace.shared.open(url)
        }
    }

    // MARK: - Badge Update

    private func updateBadge() {
        guard statusItem != nil else { return }
        if popover.isShown {
            viewModel.refresh()
            applyStatusButtonAppearance(hiddenCount: viewModel.scanResult.hiddenItems.count)
        } else {
            let count = TrayScanner.shared.quickHiddenCount()
            applyStatusButtonAppearance(hiddenCount: count)
        }
    }

    private func applyStatusButtonAppearance(hiddenCount: Int) {
        guard let button = statusItem?.button else { return }
        let symbolName = hiddenCount > 0 ? "chevron.up.circle.fill" : "chevron.up"
        let config = NSImage.SymbolConfiguration(pointSize: 12, weight: .semibold)
        if let image = NSImage(systemSymbolName: symbolName, accessibilityDescription: "TrayBox")?.withSymbolConfiguration(config) {
            image.isTemplate = true
            button.image = image
        }

        if hiddenCount > 0 {
            let attrs: [NSAttributedString.Key: Any] = [
                .font: NSFont.monospacedDigitSystemFont(ofSize: 10.5, weight: .semibold),
                .baselineOffset: 0.5
            ]
            button.attributedTitle = NSAttributedString(string: "\(hiddenCount)", attributes: attrs)
            button.toolTip = "TrayBox：\(hiddenCount) 个托盘图标被隐藏（左键 / ⌃⌥T 展开，右键菜单）"
        } else {
            button.title = ""
            button.toolTip = "TrayBox：托盘收纳盒（左键 / ⌃⌥T 展开，右键菜单）"
        }
    }

    // MARK: - Global HotKey (⌃⌥T, requires no extra permission)

    private func registerGlobalHotKey() {
        var eventType = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        let status = InstallEventHandler(
            GetApplicationEventTarget(),
            { _, _, _ -> OSStatus in
                DispatchQueue.main.async {
                    if let delegate = AppDelegate.sharedInstance, let button = delegate.statusItem?.button {
                        delegate.togglePopover(button)
                    }
                }
                return noErr
            },
            1,
            &eventType,
            nil,
            &hotKeyHandlerRef
        )
        guard status == noErr else { return }

        let hotKeyID = EventHotKeyID(signature: OSType(0x54524258), id: 1) // 'TRBX'
        let modifiers = UInt32(controlKey | optionKey)
        let keyCode = UInt32(kVK_ANSI_T)
        RegisterEventHotKey(keyCode, modifiers, hotKeyID, GetApplicationEventTarget(), 0, &hotKeyRef)
    }

    private func unregisterGlobalHotKey() {
        if let ref = hotKeyRef {
            UnregisterEventHotKey(ref)
            hotKeyRef = nil
        }
        if let handler = hotKeyHandlerRef {
            RemoveEventHandler(handler)
            hotKeyHandlerRef = nil
        }
    }

    // MARK: - Outside Click Monitor

    private func installOutsideClickMonitor() {
        removeOutsideClickMonitor()
        eventMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
            self?.closePopover()
        }
    }

    private func removeOutsideClickMonitor() {
        if let monitor = eventMonitor {
            NSEvent.removeMonitor(monitor)
            eventMonitor = nil
        }
    }
}
