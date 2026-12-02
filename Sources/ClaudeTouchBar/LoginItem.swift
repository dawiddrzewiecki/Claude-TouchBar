import Foundation
import ServiceManagement

enum LoginItem {
    private static let label = "com.claudetouchbar.app.login"

    private static var agentURL: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/LaunchAgents/\(label).plist")
    }

    private static var hasLegacyAgent: Bool {
        FileManager.default.fileExists(atPath: agentURL.path)
    }

    static var isEnabled: Bool {
        if #available(macOS 13.0, *), SMAppService.mainApp.status == .enabled { return true }
        return hasLegacyAgent
    }

    static func toggle() throws {
        if isEnabled { try disable() } else { try enable() }
    }

    static func enable() throws {
        if #available(macOS 13.0, *) {
            try SMAppService.mainApp.register()
            try removeLegacyAgent()
            return
        }
        let plist: [String: Any] = [
            "Label": label,
            "ProgramArguments": ["/usr/bin/open", "-g", Bundle.main.bundlePath],
            "RunAtLoad": true,
            "ProcessType": "Interactive",
        ]
        let data = try PropertyListSerialization.data(fromPropertyList: plist, format: .xml, options: 0)
        try FileManager.default.createDirectory(at: agentURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        try data.write(to: agentURL, options: .atomic)
    }

    static func disable() throws {
        try removeLegacyAgent()
        if #available(macOS 13.0, *), SMAppService.mainApp.status == .enabled {
            try SMAppService.mainApp.unregister()
        }
    }

    private static func removeLegacyAgent() throws {
        if hasLegacyAgent { try FileManager.default.removeItem(at: agentURL) }
    }
}
