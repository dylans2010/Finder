import Foundation

/// A plain-text summary for support requests. It deliberately contains no paths
/// of user content and no extension command text: preference values that are
/// lists or paths are reduced to counts or "set".
nonisolated struct DiagnosticsReport: Sendable {
    struct Permission: Sendable {
        var name: String
        var status: PermissionStatus
    }

    var appVersion: String
    var systemVersion: String
    var fullDiskAccess: PermissionStatus
    var folderPermissions: [Permission]
    var extensionCount: Int
    var enabledExtensionCount: Int
    var approvedExtensionCount: Int
    var settings: [(key: String, value: String)]

    static var currentAppVersion: String {
        let info = Bundle.main.infoDictionary
        let version = info?["CFBundleShortVersionString"] as? String ?? "?"
        let build = info?["CFBundleVersion"] as? String ?? "?"
        return "\(version) (\(build))"
    }

    static var currentSystemVersion: String {
        ProcessInfo.processInfo.operatingSystemVersionString
    }

    /// Every app preference, rendered without revealing paths or list contents.
    static func settingsSnapshot(_ defaults: UserDefaults) -> [(key: String, value: String)] {
        PreferenceKey.allKeys.sorted().map { key in
            (key, describe(defaults.object(forKey: key)))
        }
    }

    static func describe(_ value: Any?) -> String {
        switch value {
        case nil:
            return "default"
        case let number as NSNumber:
            if CFGetTypeID(number) == CFBooleanGetTypeID() { return number.boolValue ? "on" : "off" }
            return number.stringValue
        case let string as String:
            // Paths (terminal, editor, custom startup folder) are only reported as present.
            if string.isEmpty { return "empty" }
            return string.contains("/") || string.contains("~") || string.count > 40 ? "set" : string
        case let array as [Any]:
            return "\(array.count) item(s)"
        case let dictionary as [String: Any]:
            return "\(dictionary.count) entr(ies)"
        default:
            return "set"
        }
    }

    static func describe(_ status: PermissionStatus) -> String {
        switch status {
        case .granted: "granted"
        case .denied: "denied"
        case .unknown: "unknown"
        case .notRequested: "not requested"
        }
    }

    var text: String {
        var lines = [
            "Win Finder Diagnostics",
            "Generated: \(Date().formatted(.iso8601))",
            "",
            "App version: \(appVersion)",
            "macOS: \(systemVersion)",
            "",
            "Permissions",
            "  Full Disk Access: \(Self.describe(fullDiskAccess))",
        ]
        lines += folderPermissions.map { "  \($0.name): \(Self.describe($0.status))" }
        lines += [
            "",
            "Extensions",
            "  Installed: \(extensionCount)",
            "  Enabled: \(enabledExtensionCount)",
            "  Approved: \(approvedExtensionCount)",
            "",
            "Settings",
        ]
        lines += settings.map { "  \($0.key) = \($0.value)" }
        return lines.joined(separator: "\n") + "\n"
    }
}

extension DiagnosticsReport {
    /// Writes the report atomically, off the main actor.
    @concurrent
    nonisolated static func write(_ text: String, to url: URL) async throws {
        try Data(text.utf8).write(to: url, options: .atomic)
    }
}
