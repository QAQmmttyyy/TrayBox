import Cocoa
import ApplicationServices
import CoreGraphics
import Darwin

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
    let xPosition: CGFloat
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

    /// Trigger the tray item's native menu via Accessibility (no Screen Recording).
    @discardableResult
    func trigger(item: TrayItem) -> Bool {
        if let ax = item.axElement {
            let pressErr = AXUIElementPerformAction(ax, kAXPressAction as CFString)
            if pressErr == .success {
                return true
            }
            let menuErr = AXUIElementPerformAction(ax, "AXShowMenu" as CFString)
            if menuErr == .success {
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
            xPosition: win.frame.minX,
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
