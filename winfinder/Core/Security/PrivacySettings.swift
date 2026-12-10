import AppKit
import OSLog

/// Deep links into System Settings ▸ Privacy & Security.
enum PrivacySettings {
    case fullDiskAccess
    case filesAndFolders

    private var url: URL? {
        switch self {
        case .fullDiskAccess:
            URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_AllFiles")
        case .filesAndFolders:
            URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_FilesAndFolders")
        }
    }

    func open() {
        guard let url, NSWorkspace.shared.open(url) else {
            Log.security.error("Could not open System Settings privacy pane")
            return
        }
    }
}
