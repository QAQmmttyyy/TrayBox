import Cocoa
import ApplicationServices
import CoreGraphics
import Darwin

struct TrayMenuEntry {
    let title: String
    let isSeparator: Bool
    let isEnabled: Bool
    let markChar: String?
    let axElement: AXUIElement
    let children: [TrayMenuEntry]
}

struct TrayItem: Identifiable {
    let id: String
    let pid: pid_t
    let windowID: CGWindowID
    let displayName: String
    let subtitle: String?
    let badgeText: String?
    let icon: NSImage
    let isHidden: Bool
    let isSystemItem: Bool
    let hasInlineMenu: Bool
    let xPosition: CGFloat
    let frame: CGRect
    let axElement: AXUIElement?
    let appBundleURL: URL?
}

struct TrayScanResult {
    let items: [TrayItem]
    let isAccessibilityTrusted: Bool
    let unresolvedSystemCount: Int

    var hiddenItems: [TrayItem] {
        items.filter { $0.isHidden }
    }

    var visibleThirdPartyItems: [TrayItem] {
        items.filter { !$0.isHidden && !$0.isSystemItem }
    }

    var visibleSystemItems: [TrayItem] {
        items.filter { !$0.isHidden && $0.isSystemItem }
    }

    var totalSystemCount: Int {
        visibleSystemItems.count + unresolvedSystemCount
    }

    var totalDisplayCount: Int {
        items.count + unresolvedSystemCount
    }
}

final class TrayScanner {
    static let shared = TrayScanner()

    private struct RawStatusWindow {
        let windowID: CGWindowID
        let pid: pid_t
        let ownerName: String
        let frame: CGRect
        let isOnScreen: Bool
    }

    private struct RawAXItem {
        let element: AXUIElement
        let identifier: String
        let title: String
        let description: String
        let position: CGPoint
        let size: CGSize
    }

    private let selfPID = ProcessInfo.processInfo.processIdentifier

    private let systemOwnerNames: Set<String> = [
        "控制中心", "Control Center", "ControlCenter",
        "TextInputMenuAgent", "SystemUIServer", "Spotlight", "聚焦"
    ]

    /// Lightweight count of hidden status bar items (pure window-metadata call, <1ms, no Screen Recording).
    func quickHiddenCount() -> Int {
        let windows = fetchStatusWindows()
        let notchRightX = mainScreenNotchRightEdgeX()
        let trusted = AXIsProcessTrusted()
        return windows.filter { win in
            let isControlCenter = (win.ownerName == "控制中心" || win.ownerName == "Control Center" || win.ownerName == "ControlCenter")
            if !trusted && isControlCenter {
                return false
            }
            if systemOwnerNames.contains(win.ownerName) && !win.isOnScreen && win.frame.minX >= notchRightX {
                return false
            }
            return isWindowHidden(win, notchRightX: notchRightX)
        }.count
    }

    /// Full scan matching CG status windows with AXExtrasMenuBar elements.
    func scan() -> TrayScanResult {
        let trusted = AXIsProcessTrusted()
        let windows = fetchStatusWindows()
        let notchRightX = mainScreenNotchRightEdgeX()

        // Group status windows by PID
        var windowsByPID: [pid_t: [RawStatusWindow]] = [:]
        for w in windows {
            windowsByPID[w.pid, default: []].append(w)
        }

        var result: [TrayItem] = []
        var unresolvedSystemCount = 0

        if trusted {
            // Query AXExtrasMenuBar for every PID that owns a status window
            for (pid, pidWindows) in windowsByPID {
                let axItems = fetchAXExtraItems(for: pid)
                let ownerName = pidWindows.first?.ownerName ?? ""
                let isSystem = systemOwnerNames.contains(ownerName)

                if axItems.isEmpty {
                    // Fallback: some processes may not expose AXExtrasMenuBar; keep genuinely on-screen or notch-hidden third-party windows
                    for win in pidWindows {
                        if isSystem && !win.isOnScreen && win.frame.minX >= notchRightX {
                            continue
                        }
                        let hidden = isWindowHidden(win, notchRightX: notchRightX)
                        result.append(makeItem(
                            win: win,
                            ax: nil,
                            isHidden: hidden,
                            isSystem: isSystem
                        ))
                    }
                    continue
                }

                // Match each AX item to the closest status window of the same PID
                var remainingWindows = pidWindows
                for ax in axItems {
                    var bestIdx: Int?
                    var bestDist: CGFloat = .greatestFiniteMagnitude
                    for (idx, win) in remainingWindows.enumerated() {
                        let dist = abs(win.frame.minX - ax.position.x)
                        if dist < bestDist {
                            bestDist = dist
                            bestIdx = idx
                        }
                    }

                    if let idx = bestIdx {
                        let win = remainingWindows.remove(at: idx)
                        let hidden = isWindowHidden(win, notchRightX: notchRightX)
                        result.append(makeItem(
                            win: win,
                            ax: ax,
                            isHidden: hidden,
                            isSystem: isSystem
                        ))
                    } else {
                        // AX item exists without matching CGWindow (rare): treat as hidden if left of notch right edge
                        let hidden = ax.position.x < notchRightX
                        let syntheticWin = RawStatusWindow(
                            windowID: 0,
                            pid: pid,
                            ownerName: ownerName,
                            frame: CGRect(origin: ax.position, size: ax.size),
                            isOnScreen: !hidden
                        )
                        result.append(makeItem(
                            win: syntheticWin,
                            ax: ax,
                            isHidden: hidden,
                            isSystem: isSystem
                        ))
                    }
                }
            }
        } else {
            // Without Accessibility permission, show all third-party items accurately;
            // collapse Control Center sub-windows instead of repeating identical "控制中心" cards.
            for win in windows {
                let isSystem = systemOwnerNames.contains(win.ownerName)
                if isSystem && !win.isOnScreen && win.frame.minX >= notchRightX {
                    continue
                }
                let isControlCenter = (win.ownerName == "控制中心" || win.ownerName == "Control Center" || win.ownerName == "ControlCenter")
                if isControlCenter {
                    unresolvedSystemCount += 1
                    continue
                }
                let hidden = isWindowHidden(win, notchRightX: notchRightX)
                result.append(makeItem(win: win, ax: nil, isHidden: hidden, isSystem: isSystem))
            }
        }

        // Sort: left-to-right for hidden (or most-recently-pushed near notch first), right-to-left or left-to-right for visible
        result.sort { a, b in
            if a.isHidden != b.isHidden { return a.isHidden && !b.isHidden }
            if a.isSystemItem != b.isSystemItem { return !a.isSystemItem && b.isSystemItem }
            return a.xPosition < b.xPosition
        }

        return TrayScanResult(
            items: result,
            isAccessibilityTrusted: trusted,
            unresolvedSystemCount: unresolvedSystemCount
        )
    }

    /// Read real native AXMenu entries exposed by this tray item (works even when hidden behind the notch!).
    func inlineMenuEntries(for item: TrayItem) -> [TrayMenuEntry] {
        guard let ax = item.axElement else { return [] }
        return readMenuEntries(from: ax, depth: 0)
    }

    /// Execute AXPress on a background queue so synchronous NSMenu IPC never freezes TrayBox.
    func performAXPressAsync(_ element: AXUIElement) {
        DispatchQueue.global(qos: .userInitiated).async {
            let err = AXUIElementPerformAction(element, kAXPressAction as CFString)
            if err != .success {
                _ = AXUIElementPerformAction(element, "AXShowMenu" as CFString)
            }
        }
    }

    enum TeleportEdge {
        case leftOf
        case rightOf
    }

    struct TeleportReturnContext {
        let movedWindowID: CGWindowID
        let movedPID: pid_t
        let anchorWindowID: CGWindowID
        let edge: TeleportEdge
    }

    private let windowIDField = CGEventField(rawValue: 0x33)!

    /// Look up the item's live CG status-bar window ID, bounds, and on-screen status.
    func liveStatusWindow(for item: TrayItem) -> (windowID: CGWindowID, frame: CGRect, isOnScreen: Bool)? {
        let windows = fetchStatusWindows().filter { $0.pid == item.pid }
        if item.windowID != 0, let exact = windows.first(where: { $0.windowID == item.windowID }) {
            return (exact.windowID, exact.frame, exact.isOnScreen)
        }
        if let closest = windows.min(by: { abs($0.frame.minX - item.xPosition) < abs($1.frame.minX - item.xPosition) }) {
            return (closest.windowID, closest.frame, closest.isOnScreen)
        }
        return nil
    }

    /// Look up any status-bar window (including TrayBox itself if needed) by windowID.
    private func liveStatusWindow(byWindowID wid: CGWindowID) -> RawStatusWindow? {
        guard let rawList = CGWindowListCopyWindowInfo([.optionAll], kCGNullWindowID) as? [[String: Any]] else {
            return nil
        }
        for entry in rawList {
            guard let id = entry[kCGWindowNumber as String] as? Int, CGWindowID(id) == wid else { continue }
            guard let boundsDict = entry[kCGWindowBounds as String] as? [String: Any],
                  let frame = CGRect(dictionaryRepresentation: boundsDict as CFDictionary) else { continue }
            return RawStatusWindow(
                windowID: wid,
                pid: entry[kCGWindowOwnerPID as String] as? pid_t ?? 0,
                ownerName: entry[kCGWindowOwnerName as String] as? String ?? "",
                frame: frame,
                isOnScreen: entry[kCGWindowIsOnscreen as String] as? Bool ?? false
            )
        }
        return nil
    }

    /// Teleport ANY hidden status bar item (even the 20th hidden icon behind the notch!)
    /// directly to the visible right side of the menu bar using macOS WindowServer Cmd-Drag events
    /// (Session tap + PID dual-post). Returns a context to restore its exact original slot later.
    func teleportToVisibleRight(
        item: TrayItem,
        completion: @escaping (TeleportReturnContext?, (windowID: CGWindowID, frame: CGRect, isOnScreen: Bool)?) -> Void
    ) {
        DispatchQueue.global(qos: .userInitiated).async {
            let allWindows = self.fetchStatusWindows().sorted { $0.frame.minX < $1.frame.minX }
            guard let sourceWin = allWindows.first(where: { $0.windowID == item.windowID })
                    ?? allWindows.first(where: { $0.pid == item.pid }) else {
                DispatchQueue.main.async { completion(nil, nil) }
                return
            }

            let notchRightX = self.mainScreenNotchRightEdgeX()
            // Pick a visible anchor near the right side of the menu bar (prefer rightmost visible third-party item)
            let visibleCandidates = allWindows.filter {
                $0.isOnScreen && $0.windowID != sourceWin.windowID && !self.systemOwnerNames.contains($0.ownerName)
            }
            let anchorWin: RawStatusWindow?
            let dropEdge: TeleportEdge
            if let rightmostThirdParty = visibleCandidates.last {
                anchorWin = rightmostThirdParty
                dropEdge = .rightOf
            } else if let leftmostVisible = allWindows.first(where: {
                $0.isOnScreen && $0.windowID != sourceWin.windowID && ($0.frame.minX >= notchRightX || notchRightX == 0)
            }) {
                // Never drop past pinned right-edge system items (Clock / Control Center); insert just before the leftmost visible one
                anchorWin = leftmostVisible
                dropEdge = .leftOf
            } else {
                anchorWin = nil
                dropEdge = .rightOf
            }

            guard let targetAnchor = anchorWin else {
                DispatchQueue.main.async { completion(nil, (sourceWin.windowID, sourceWin.frame, sourceWin.isOnScreen)) }
                return
            }

            // Record neighbor so we can return the icon to its exact original position afterward
            var returnCtx: TeleportReturnContext?
            if let idx = allWindows.firstIndex(where: { $0.windowID == sourceWin.windowID }) {
                if idx + 1 < allWindows.count {
                    returnCtx = TeleportReturnContext(
                        movedWindowID: sourceWin.windowID,
                        movedPID: sourceWin.pid,
                        anchorWindowID: allWindows[idx + 1].windowID,
                        edge: .leftOf
                    )
                } else if idx - 1 >= 0 {
                    returnCtx = TeleportReturnContext(
                        movedWindowID: sourceWin.windowID,
                        movedPID: sourceWin.pid,
                        anchorWindowID: allWindows[idx - 1].windowID,
                        edge: .rightOf
                    )
                }
            }

            let savedCursor = CGEvent(source: nil)?.location
            self.performMenuBarMove(
                sourceWID: sourceWin.windowID,
                sourcePID: sourceWin.pid,
                anchorWID: targetAnchor.windowID,
                anchorFrame: targetAnchor.frame,
                edge: dropEdge
            )

            // Wait up to 300ms for macOS to finish sliding the item on-screen
            var latest: (windowID: CGWindowID, frame: CGRect, isOnScreen: Bool)?
            for _ in 0..<15 {
                usleep(20_000)
                if let w = self.liveStatusWindow(byWindowID: sourceWin.windowID), w.isOnScreen {
                    latest = (w.windowID, w.frame, true)
                    break
                }
            }
            if latest == nil, let w = self.liveStatusWindow(byWindowID: sourceWin.windowID) {
                latest = (w.windowID, w.frame, w.isOnScreen)
            }

            if let saved = savedCursor {
                CGWarpMouseCursorPosition(saved)
            }

            DispatchQueue.main.async {
                completion(returnCtx, latest)
            }
        }
    }

    /// Teleport a previously moved item right back to its original neighbor slot.
    func restoreTeleportedItem(_ ctx: TeleportReturnContext, completion: (() -> Void)? = nil) {
        DispatchQueue.global(qos: .userInitiated).async {
            let savedCursor = CGEvent(source: nil)?.location
            if let anchor = self.liveStatusWindow(byWindowID: ctx.anchorWindowID) {
                self.performMenuBarMove(
                    sourceWID: ctx.movedWindowID,
                    sourcePID: ctx.movedPID,
                    anchorWID: anchor.windowID,
                    anchorFrame: anchor.frame,
                    edge: ctx.edge
                )
                usleep(120_000)
            }
            if let saved = savedCursor {
                CGWarpMouseCursorPosition(saved)
            }
            DispatchQueue.main.async {
                completion?()
            }
        }
    }

    private func performMenuBarMove(
        sourceWID: CGWindowID,
        sourcePID: pid_t,
        anchorWID: CGWindowID,
        anchorFrame: CGRect,
        edge: TeleportEdge
    ) {
        guard let source = CGEventSource(stateID: .hidSystemState) else { return }
        let endX = (edge == .rightOf) ? anchorFrame.maxX : anchorFrame.minX
        let endPt = CGPoint(x: endX, y: anchorFrame.midY)

        guard let down = makeMenuBarCGEvent(
            type: .leftMouseDown,
            flags: .maskCommand,
            location: CGPoint(x: 20_000, y: 20_000),
            targetWID: sourceWID,
            ownerPID: sourcePID,
            source: source
        ),
        let up = makeMenuBarCGEvent(
            type: .leftMouseUp,
            flags: [],
            location: endPt,
            targetWID: anchorWID,
            ownerPID: sourcePID,
            source: source
        ) else { return }

        postDual(down, pid: sourcePID)
        usleep(50_000)
        postDual(up, pid: sourcePID)
    }

    private func makeMenuBarCGEvent(
        type: CGEventType,
        flags: CGEventFlags,
        location: CGPoint,
        targetWID: CGWindowID,
        ownerPID: pid_t,
        source: CGEventSource
    ) -> CGEvent? {
        guard let ev = CGEvent(mouseEventSource: source, mouseType: type, mouseCursorPosition: location, mouseButton: .left) else {
            return nil
        }
        ev.flags = flags
        ev.setIntegerValueField(.eventTargetUnixProcessID, value: Int64(ownerPID))
        ev.setIntegerValueField(.mouseEventWindowUnderMousePointer, value: Int64(targetWID))
        ev.setIntegerValueField(.mouseEventWindowUnderMousePointerThatCanHandleThisEvent, value: Int64(targetWID))
        ev.setIntegerValueField(windowIDField, value: Int64(targetWID))
        return ev
    }

    private func postDual(_ event: CGEvent, pid: pid_t) {
        event.post(tap: .cgSessionEventTap)
        usleep(10_000)
        event.postToPid(pid)
    }

    /// Send a real left click to a visible status bar item using dual-post + HID fallback.
    func clickVisibleStatusItem(windowID: CGWindowID, pid: pid_t, frame: CGRect, restoreCursor: Bool = true) {
        let point = CGPoint(x: frame.midX, y: frame.midY)
        let savedCursor = CGEvent(source: nil)?.location
        if let move = CGEvent(mouseEventSource: nil, mouseType: .mouseMoved, mouseCursorPosition: point, mouseButton: .left) {
            move.post(tap: .cghidEventTap)
        }
        if let down = CGEvent(mouseEventSource: nil, mouseType: .leftMouseDown, mouseCursorPosition: point, mouseButton: .left) {
            down.setIntegerValueField(.mouseEventClickState, value: 1)
            down.post(tap: .cghidEventTap)
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.035) {
            if let up = CGEvent(mouseEventSource: nil, mouseType: .leftMouseUp, mouseCursorPosition: point, mouseButton: .left) {
                up.setIntegerValueField(.mouseEventClickState, value: 1)
                up.post(tap: .cghidEventTap)
            }
            if restoreCursor, let saved = savedCursor {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.06) {
                    CGWarpMouseCursorPosition(saved)
                }
            }
        }
    }

    /// Snapshot all currently on-screen non-status-bar window IDs for a PID (used to detect newly opened menus/popovers).
    func onScreenPopupWindowIDs(for pid: pid_t) -> Set<CGWindowID> {
        guard let rawList = CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]] else {
            return []
        }
        var ids = Set<CGWindowID>()
        for entry in rawList {
            guard let ownerPID = entry[kCGWindowOwnerPID as String] as? pid_t, ownerPID == pid else { continue }
            guard let layer = entry[kCGWindowLayer as String] as? Int, layer != 25 else { continue }
            if let wid = entry[kCGWindowNumber as String] as? Int {
                ids.insert(CGWindowID(wid))
            }
        }
        return ids
    }

    /// Check whether a process currently has a visible menu / newly opened popup window open.
    func hasVisiblePopupOrMenu(for pid: pid_t, baselineWindowIDs: Set<CGWindowID>) -> Bool {
        guard let rawList = CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]] else {
            return false
        }
        for entry in rawList {
            guard let ownerPID = entry[kCGWindowOwnerPID as String] as? pid_t, ownerPID == pid else { continue }
            guard let layer = entry[kCGWindowLayer as String] as? Int else { continue }
            if layer >= 100 {
                return true
            }
            if layer != 25, let wid = entry[kCGWindowNumber as String] as? Int, !baselineWindowIDs.contains(CGWindowID(wid)) {
                return true
            }
        }
        return false
    }

    /// Trigger a fallback AXPress / app activation.
    @discardableResult
    func triggerFallback(item: TrayItem) -> Bool {
        if let ax = item.axElement {
            let err = AXUIElementPerformAction(ax, kAXPressAction as CFString)
            if err == .success {
                return true
            }
        }
        return activateApp(for: item)
    }

    /// Bring the owning application to the foreground.
    @discardableResult
    func activateApp(for item: TrayItem) -> Bool {
        if let running = NSRunningApplication(processIdentifier: item.pid),
           running.activationPolicy == .regular {
            return running.activate(options: [.activateAllWindows])
        }
        if let url = item.appBundleURL {
            NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration())
            return true
        }
        return false
    }

    // MARK: - Private Helpers

    private func mainScreenNotchRightEdgeX() -> CGFloat {
        // Primary display (menu bar origin at (0,0) in CG coordinates)
        guard let screen = NSScreen.screens.first else { return 0 }
        if let topRight = screen.auxiliaryTopRightArea, topRight.width > 0 {
            return topRight.minX
        }
        return 0
    }

    private func isWindowHidden(_ win: RawStatusWindow, notchRightX: CGFloat) -> Bool {
        if !win.isOnScreen {
            return true
        }
        if notchRightX > 0 && win.frame.minX < notchRightX - 4 {
            return true
        }
        return false
    }

    private func fetchStatusWindows() -> [RawStatusWindow] {
        guard let rawList = CGWindowListCopyWindowInfo([.optionAll], kCGNullWindowID) as? [[String: Any]] else {
            return []
        }

        var windows: [RawStatusWindow] = []
        for entry in rawList {
            guard let layer = entry[kCGWindowLayer as String] as? Int, layer == 25 else { continue }
            guard let pid = entry[kCGWindowOwnerPID as String] as? pid_t, pid != selfPID else { continue }
            guard let boundsDict = entry[kCGWindowBounds as String] as? [String: Any],
                  let frame = CGRect(dictionaryRepresentation: boundsDict as CFDictionary) else { continue }

            // Status bar items sit at the top strip (y around 0, height <= 50)
            guard frame.minY >= -2 && frame.minY <= 12 && frame.height > 10 && frame.height <= 50 && frame.width > 1 else {
                continue
            }

            let wid = entry[kCGWindowNumber as String] as? CGWindowID ?? 0
            let ownerName = entry[kCGWindowOwnerName as String] as? String ?? "Unknown"
            let onScreen = entry[kCGWindowIsOnscreen as String] as? Bool ?? false

            windows.append(RawStatusWindow(
                windowID: wid,
                pid: pid,
                ownerName: ownerName,
                frame: frame,
                isOnScreen: onScreen
            ))
        }
        return windows
    }

    private func fetchAXExtraItems(for pid: pid_t) -> [RawAXItem] {
        let axApp = AXUIElementCreateApplication(pid)
        var extrasRef: CFTypeRef?
        guard AXUIElementCopyAttributeValue(axApp, "AXExtrasMenuBar" as CFString, &extrasRef) == .success,
              let extras = extrasRef else {
            return []
        }

        var childrenRef: CFTypeRef?
        guard AXUIElementCopyAttributeValue(extras as! AXUIElement, kAXChildrenAttribute as CFString, &childrenRef) == .success,
              let children = childrenRef as? [AXUIElement] else {
            return []
        }

        return children.map { child in
            let identifier = copyStringAttr(child, kAXIdentifierAttribute as CFString) ?? ""
            let title = copyStringAttr(child, kAXTitleAttribute as CFString) ?? ""
            let description = copyStringAttr(child, kAXDescriptionAttribute as CFString) ?? ""

            var pos = CGPoint.zero
            var size = CGSize.zero
            var posRef: CFTypeRef?
            var sizeRef: CFTypeRef?
            if AXUIElementCopyAttributeValue(child, kAXPositionAttribute as CFString, &posRef) == .success,
               let p = posRef {
                AXValueGetValue(p as! AXValue, .cgPoint, &pos)
            }
            if AXUIElementCopyAttributeValue(child, kAXSizeAttribute as CFString, &sizeRef) == .success,
               let s = sizeRef {
                AXValueGetValue(s as! AXValue, .cgSize, &size)
            }

            return RawAXItem(
                element: child,
                identifier: identifier,
                title: title,
                description: description,
                position: pos,
                size: size
            )
        }
    }

    private func copyStringAttr(_ element: AXUIElement, _ attr: CFString) -> String? {
        var ref: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, attr, &ref) == .success else { return nil }
        return ref as? String
    }

    private func copyBoolAttr(_ element: AXUIElement, _ attr: CFString, default defaultValue: Bool) -> Bool {
        var ref: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, attr, &ref) == .success, let num = ref as? NSNumber else {
            return defaultValue
        }
        return num.boolValue
    }

    private func hasAXMenuChild(_ element: AXUIElement) -> Bool {
        var childrenRef: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, kAXChildrenAttribute as CFString, &childrenRef) == .success,
              let children = childrenRef as? [AXUIElement] else {
            return false
        }
        for child in children {
            if copyStringAttr(child, kAXRoleAttribute as CFString) == (kAXMenuRole as String) {
                var itemsRef: CFTypeRef?
                if AXUIElementCopyAttributeValue(child, kAXChildrenAttribute as CFString, &itemsRef) == .success,
                   let items = itemsRef as? [AXUIElement], !items.isEmpty {
                    return true
                }
            }
        }
        return false
    }

    private func readMenuEntries(from container: AXUIElement, depth: Int) -> [TrayMenuEntry] {
        guard depth < 3 else { return [] }
        var childrenRef: CFTypeRef?
        guard AXUIElementCopyAttributeValue(container, kAXChildrenAttribute as CFString, &childrenRef) == .success,
              let children = childrenRef as? [AXUIElement] else {
            return []
        }

        // Find the AXMenu child under this AXMenuBarItem or AXMenuItem
        guard let menuEl = children.first(where: { copyStringAttr($0, kAXRoleAttribute as CFString) == (kAXMenuRole as String) }) else {
            return []
        }

        var itemsRef: CFTypeRef?
        guard AXUIElementCopyAttributeValue(menuEl, kAXChildrenAttribute as CFString, &itemsRef) == .success,
              let menuItems = itemsRef as? [AXUIElement] else {
            return []
        }

        var entries: [TrayMenuEntry] = []
        for item in menuItems {
            let title = copyStringAttr(item, kAXTitleAttribute as CFString) ?? ""
            let enabled = copyBoolAttr(item, kAXEnabledAttribute as CFString, default: true)
            let mark = copyStringAttr(item, kAXMenuItemMarkCharAttribute as CFString)
            let subEntries = readMenuEntries(from: item, depth: depth + 1)
            let isSeparator = title.isEmpty && subEntries.isEmpty

            // Avoid consecutive or leading/trailing separators
            if isSeparator && (entries.isEmpty || entries.last?.isSeparator == true) {
                continue
            }

            entries.append(TrayMenuEntry(
                title: title,
                isSeparator: isSeparator,
                isEnabled: enabled,
                markChar: mark,
                axElement: item,
                children: subEntries
            ))
        }

        if entries.last?.isSeparator == true {
            entries.removeLast()
        }
        return entries
    }

    private func makeItem(
        win: RawStatusWindow,
        ax: RawAXItem?,
        isHidden: Bool,
        isSystem: Bool
    ) -> TrayItem {
        let bundleURL = outerAppBundleURL(for: win.pid)
        let bundleDisplayName = bundleURL.flatMap { friendlyBundleName(for: $0) }
        let axTitle = ax?.title.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let axDesc = ax?.description.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let axID = ax?.identifier ?? ""

        let displayName: String
        var subtitle: String?
        var badgeText: String?

        if win.ownerName == "控制中心" || win.ownerName == "Control Center" || win.ownerName == "ControlCenter" {
            let parts = axDesc.split(separator: "，", maxSplits: 1).map(String.init)
            let commaParts = parts.count > 1 ? parts : axDesc.split(separator: ",", maxSplits: 1).map(String.init)
            if !axDesc.isEmpty {
                displayName = commaParts.first ?? axDesc
                if commaParts.count > 1 {
                    subtitle = commaParts[1].trimmingCharacters(in: .whitespaces)
                }
            } else {
                displayName = win.ownerName
            }
        } else if win.ownerName == "TextInputMenuAgent" {
            displayName = "输入法"
            if !axDesc.isEmpty { subtitle = axDesc }
        } else {
            displayName = bundleDisplayName ?? win.ownerName
            if !axTitle.isEmpty {
                if axTitle.count <= 6 && axTitle != displayName {
                    badgeText = axTitle
                } else if axTitle != displayName {
                    subtitle = axTitle
                }
            } else if !axDesc.isEmpty && axDesc != displayName {
                subtitle = axDesc
            }
        }

        let icon = resolveIcon(
            pid: win.pid,
            ownerName: win.ownerName,
            axIdentifier: axID,
            axDescription: axDesc,
            bundleURL: bundleURL
        )

        let hasInline = ax.map { hasAXMenuChild($0.element) } ?? false
        let id = "\(win.pid)-\(win.windowID)-\(axID)-\(Int(win.frame.minX))"
        return TrayItem(
            id: id,
            pid: win.pid,
            windowID: win.windowID,
            displayName: displayName,
            subtitle: subtitle,
            badgeText: badgeText,
            icon: icon,
            isHidden: isHidden,
            isSystemItem: isSystem,
            hasInlineMenu: hasInline,
            xPosition: win.frame.minX,
            frame: win.frame,
            axElement: ax?.element,
            appBundleURL: bundleURL
        )
    }

    private func outerAppBundleURL(for pid: pid_t) -> URL? {
        var buf = [CChar](repeating: 0, count: 4096)
        let len = proc_pidpath(pid, &buf, UInt32(buf.count))
        guard len > 0 else { return nil }
        let path = String(cString: buf)
        var url = URL(fileURLWithPath: path)
        var found: [URL] = []
        while url.path != "/" {
            if url.pathExtension == "app" {
                found.append(url)
            }
            url.deleteLastPathComponent()
        }
        return found.last
    }

    private func friendlyBundleName(for url: URL) -> String? {
        if let bundle = Bundle(url: url) {
            if let display = bundle.localizedInfoDictionary?["CFBundleDisplayName"] as? String, !display.isEmpty {
                return display
            }
            if let name = bundle.localizedInfoDictionary?["CFBundleName"] as? String, !name.isEmpty {
                return name
            }
            if let display = bundle.infoDictionary?["CFBundleDisplayName"] as? String, !display.isEmpty {
                return display
            }
            if let name = bundle.infoDictionary?["CFBundleName"] as? String, !name.isEmpty {
                return name
            }
        }
        return url.deletingPathExtension().lastPathComponent
    }

    private func resolveIcon(
        pid: pid_t,
        ownerName: String,
        axIdentifier: String,
        axDescription: String,
        bundleURL: URL?
    ) -> NSImage {
        // System Control Center / Input menu SF Symbols for crisp native look
        if ownerName == "控制中心" || ownerName == "Control Center" || ownerName == "ControlCenter" {
            let symbolName: String
            switch axIdentifier {
            case "com.apple.menuextra.wifi": symbolName = "wifi"
            case "com.apple.menuextra.battery": symbolName = "battery.100"
            case "com.apple.menuextra.clock": symbolName = "clock"
            case "com.apple.menuextra.controlcenter": symbolName = "switch.2"
            case "com.apple.menuextra.now-playing": symbolName = "play.circle"
            case "com.apple.menuextra.bluetooth": symbolName = "dot.radiowaves.left.and.right"
            case "com.apple.menuextra.sound": symbolName = "speaker.wave.2"
            case "com.apple.menuextra.focus": symbolName = "moon.fill"
            case "com.apple.menuextra.display": symbolName = "sun.max"
            case "com.apple.menuextra.airdrop": symbolName = "airplayaudio"
            default:
                if axDescription.contains("Wi") { symbolName = "wifi" }
                else if axDescription.contains("电池") || axDescription.contains("Battery") { symbolName = "battery.100" }
                else if axDescription.contains("时钟") || axDescription.contains("Clock") { symbolName = "clock" }
                else { symbolName = "slider.horizontal.3" }
            }
            if let img = NSImage(systemSymbolName: symbolName, accessibilityDescription: ownerName) {
                return img
            }
        }

        if ownerName == "TextInputMenuAgent" {
            if let img = NSImage(systemSymbolName: "globe", accessibilityDescription: "输入法") {
                return img
            }
        }

        if let url = bundleURL {
            return NSWorkspace.shared.icon(forFile: url.path)
        }

        if let running = NSRunningApplication(processIdentifier: pid), let icon = running.icon {
            return icon
        }

        return NSImage(systemSymbolName: "app.dashed", accessibilityDescription: ownerName) ?? NSImage()
    }
}
