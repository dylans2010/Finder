import OSLog
import CoreServices
import OSLog
import Foundation

/// Registers Win Finder (or restores Finder) as the app that opens folders.
enum DefaultFolderHandler {
    private static let finderBundleID = "com.apple.finder"

    static func register(enabled: Bool) {
        guard let bundleID = Bundle.main.bundleIdentifier else { return }
        let handler = enabled ? bundleID : finderBundleID
        let status = LSSetDefaultRoleHandlerForContentType("public.folder" as CFString, .viewer, handler as CFString)
        if status != noErr {
            Log.lifecycle.error("Could not set the default folder handler (OSStatus \(status))")
        }
    }
}
