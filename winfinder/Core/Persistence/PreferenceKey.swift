import Foundation

/// Every `UserDefaults` key the app reads or writes. Raw values are part of the
/// on-disk format: changing one orphans existing user settings.
nonisolated enum PreferenceKey {
    static let recentPaths = "winfinder.recentPaths"
    static let useAsDefaultFolderHandler = "winfinder.useAsDefaultFolderHandler"
    static let trustedExtensions = "winfinder.trustedExtensions"
    static let settingsTab = "winfinder.settingsTab"
    static let fileTableAutosave = "winfinder.fileTable"
    static let showHiddenFiles = "winfinder.showHiddenFiles"
    static let folderBookmarks = "winfinder.folderBookmarks"
    static let requestedFolderPermissions = "winfinder.requestedFolderPermissions"
    static let didShowPermissionsOnboarding = "winfinder.didShowPermissionsOnboarding"
    static let favoriteFolders = "winfinder.favoriteFolders"
    static let terminalApplication = "winfinder.terminalApplication"
    static let recentCommands = "winfinder.recentCommands"
    static let favoritesExpanded = "winfinder.sidebar.favoritesExpanded"
    static let locationsExpanded = "winfinder.sidebar.locationsExpanded"
    static let devicesExpanded = "winfinder.sidebar.devicesExpanded"
    static let recentsExpanded = "winfinder.sidebar.recentsExpanded"

    /// Per-window values restored by the system (`@SceneStorage`).
    enum Scene {
        static let currentPath = "winfinder.currentPath"
        static let sidebarVisible = "winfinder.sidebarVisible"
        static let inspectorVisible = "winfinder.inspectorVisible"
    }
}
