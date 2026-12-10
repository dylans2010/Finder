import Foundation

/// Composition root: the app-lifetime state shared by every window.
final class AppServices {
    let recents: RecentLocations
    let volumes = VolumeMonitor()
    let extensions: ExtensionStore
    let router = WindowRouter()
    let permissions: PermissionsStore
    let folderAccess: FolderAccessStore
    let favorites: FavoriteFolders
    let templates = FileTemplateStore()
    let smartFolders = SmartFolderStore()
    /// Where windows read their preferences; tests substitute in-memory defaults.
    let defaults: UserDefaults
    let folderCustomizations: FolderCustomizationStore
    let operationHistory: OperationHistory

    /// Tests pass their own defaults so they never touch the user's preferences.
    init(defaults: UserDefaults = .standard, folderCustomizationsFile: URL? = FolderCustomizationStore.defaultFileURL) {
        self.defaults = defaults
        folderCustomizations = FolderCustomizationStore(fileURL: folderCustomizationsFile)
        recents = RecentLocations(defaults: defaults)
        extensions = ExtensionStore(defaults: defaults)
        permissions = PermissionsStore(defaults: defaults)
        folderAccess = FolderAccessStore(defaults: defaults)
        favorites = FavoriteFolders(defaults: defaults)
        // Tests pass their own defaults; their operation log stays in memory.
        operationHistory = OperationHistory(fileURL: defaults === UserDefaults.standard ? OperationHistory.defaultFileURL : nil)
    }

    func start() {
        // Before anything is listed, so saved authorizations are already active.
        folderAccess.restore()
        permissions.start()
        templates.reload()
        volumes.start()
        extensions.start()
        Task { [folderCustomizations] in await folderCustomizations.load() }
    }
}
