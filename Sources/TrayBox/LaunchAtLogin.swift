import Foundation

enum LaunchAtLogin {
    static let label = "com.local.traybox"

    private static var plistURL: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/LaunchAgents/\(label).plist")
    }

    static var isEnabled: Bool {
        FileManager.default.fileExists(atPath: plistURL.path)
    }

    static func setEnabled(_ enabled: Bool) {
        let fm = FileManager.default
        if enabled {
            let appPath = Bundle.main.executablePath ?? "/Applications/TrayBox.app/Contents/MacOS/TrayBox"
            let dict: [String: Any] = [
                "Label": label,
                "ProgramArguments": [appPath],
                "RunAtLoad": true,
                "KeepAlive": false
            ]
            do {
                try fm.createDirectory(at: plistURL.deletingLastPathComponent(), withIntermediateDirectories: true)
                let data = try PropertyListSerialization.data(fromPropertyList: dict, format: .xml, options: 0)
                try data.write(to: plistURL, options: .atomic)
            } catch {
                NSLog("TrayBox LaunchAtLogin enable failed: \(error)")
            }
        } else {
            try? fm.removeItem(at: plistURL)
        }
    }
}
