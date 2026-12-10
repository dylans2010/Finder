import Foundation

/// Removes Win Finder's preferences so every setting returns to its default.
/// Files (extensions, templates, smart folders) are never touched.
nonisolated enum SettingsReset {
    /// User data rather than settings; never removed by a reset.
    static let preservedKeys: Set<String> = [PreferenceKey.favoriteFolders]
    /// Extension approvals and folder access grants. Removed only when the user
    /// asks, because losing them silently would change what can run or be read.
    static let trustKeys: Set<String> = [PreferenceKey.trustedExtensions, PreferenceKey.folderBookmarks]

    static func keys(includingTrust: Bool) -> [String] {
        PreferenceKey.allKeys.filter {
            !preservedKeys.contains($0) && (includingTrust || !trustKeys.contains($0))
        }
    }

    /// Removes the keys and returns them. Also clears the column layout AppKit
    /// saves under names derived from the file table's autosave name.
    @discardableResult
    static func reset(_ defaults: UserDefaults, includingTrust: Bool) -> [String] {
        let tableKeys = defaults.dictionaryRepresentation().keys.filter {
            ($0.hasPrefix("NSTableView") && $0.hasSuffix(" " + PreferenceKey.fileTableAutosave))
                || $0.hasPrefix(PreferenceKey.inspectionSectionExpandedPrefix)
        }
        let removed = keys(includingTrust: includingTrust) + tableKeys
        removed.forEach(defaults.removeObject(forKey:))
        return removed
    }
}
