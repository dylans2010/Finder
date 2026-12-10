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
    static let intelligenceEnabled = "winfinder.intelligenceEnabled"
    static let appearance = "winfinder.appearance"
    static let showPathBar = "winfinder.showPathBar"
    static let showStatusBar = "winfinder.showStatusBar"
    static let defaultViewMode = "winfinder.defaultViewMode"
    static let iconSize = "winfinder.iconSize"
    static let largeFileThresholdMB = "winfinder.largeFileThresholdMB"
    static let favoritesExpanded = "winfinder.sidebar.favoritesExpanded"
    static let locationsExpanded = "winfinder.sidebar.locationsExpanded"
    static let devicesExpanded = "winfinder.sidebar.devicesExpanded"
    static let recentsExpanded = "winfinder.sidebar.recentsExpanded"
    static let smartFoldersExpanded = "winfinder.sidebar.smartFoldersExpanded"
    /// Inspection: followed by an `InspectorSection` raw value.
    static let inspectionSectionExpandedPrefix = "winfinder.inspector.expanded."
    static let inspectionShowsQuickLook = "winfinder.inspector.showsQuickLook"
    static let settingsStartupLocation = "winfinder.settings.startupLocation"
    static let settingsStartupCustomPath = "winfinder.settings.startupCustomPath"
    static let settingsOpenFoldersIn = "winfinder.settings.openFoldersIn"
    static let settingsConfirmTrash = "winfinder.settings.confirmTrash"
    static let settingsNewTabLocation = "winfinder.settings.newTabLocation"
    static let settingsNewTabsInBackground = "winfinder.settings.newTabsInBackground"
    static let settingsConfirmClosingTabs = "winfinder.settings.confirmClosingTabs"
    static let settingsSearchIncludesHidden = "winfinder.settings.searchIncludesHidden"
    static let settingsSearchResultLimit = "winfinder.settings.searchResultLimit"
    static let settingsSearchPackageContents = "winfinder.settings.searchPackageContents"
    static let settingsPreferredEditor = "winfinder.settings.preferredEditor"
    static let settingsShowAdvancedMetadata = "winfinder.settings.showAdvancedMetadata"
    static let folderToolsCalculateFolderSizes = "winfinder.folderTools.calculateFolderSizes"

    /// Per-window values restored by the system (`@SceneStorage`).
    enum Scene {
        static let currentPath = "winfinder.currentPath"
        static let sidebarVisible = "winfinder.sidebarVisible"
        static let inspectorVisible = "winfinder.inspectorVisible"
        static let viewMode = "winfinder.viewMode"
        static let viewsSplitViewVisible = "winfinder.views.splitViewVisible"
        static let viewsSplitPanePath = "winfinder.views.splitPanePath"
    }

    /// Every app-wide key above (not the per-window `Scene` keys). Reset All
    /// Settings and diagnostics enumerate this; a test checks it stays complete.
    static let allKeys: [String] = [
        recentPaths, useAsDefaultFolderHandler, trustedExtensions, settingsTab, fileTableAutosave,
        showHiddenFiles, folderBookmarks, requestedFolderPermissions, didShowPermissionsOnboarding,
        favoriteFolders, terminalApplication, recentCommands, intelligenceEnabled, appearance,
        showPathBar, showStatusBar, defaultViewMode, iconSize, largeFileThresholdMB,
        favoritesExpanded, locationsExpanded, devicesExpanded, recentsExpanded, smartFoldersExpanded,
        settingsStartupLocation, settingsStartupCustomPath, settingsOpenFoldersIn, settingsConfirmTrash,
        settingsNewTabLocation, settingsNewTabsInBackground, settingsConfirmClosingTabs,
        settingsSearchIncludesHidden, settingsSearchResultLimit, settingsSearchPackageContents,
        settingsPreferredEditor, settingsShowAdvancedMetadata,
        inspectionSectionExpandedPrefix, inspectionShowsQuickLook, folderToolsCalculateFolderSizes,
    ]
}
