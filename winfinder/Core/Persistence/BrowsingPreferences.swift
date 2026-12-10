import Foundation

/// Where a new browser window (one not restored by the system) starts.
nonisolated enum StartupLocation: String, CaseIterable, Identifiable, Sendable {
    case home, desktop, documents, downloads, lastVisited, custom

    var id: String { rawValue }

    var title: String {
        switch self {
        case .home: String(localized: "Home")
        case .desktop: String(localized: "Desktop")
        case .documents: String(localized: "Documents")
        case .downloads: String(localized: "Downloads")
        case .lastVisited: String(localized: "Last Visited Folder")
        case .custom: String(localized: "Other Folder")
        }
    }

    /// The folder a new window should show. Anything that no longer exists
    /// (an ejected volume, a deleted custom folder) falls back to the home folder.
    static func resolvedPath(defaults: UserDefaults = .standard, fileManager: FileManager = .default) -> String {
        let home = fileManager.homeDirectoryForCurrentUser.path
        let location = defaults.string(forKey: PreferenceKey.settingsStartupLocation).flatMap(Self.init(rawValue:)) ?? .home
        let candidate: String?
        switch location {
        case .home: candidate = home
        case .desktop: candidate = fileManager.urls(for: .desktopDirectory, in: .userDomainMask).first?.path
        case .documents: candidate = fileManager.urls(for: .documentDirectory, in: .userDomainMask).first?.path
        case .downloads: candidate = fileManager.urls(for: .downloadsDirectory, in: .userDomainMask).first?.path
        case .lastVisited:
            candidate = (defaults.stringArray(forKey: PreferenceKey.recentPaths) ?? [])
                .first { $0.hasPrefix("/") && DirectoryLister.isDirectory(atPath: $0) }
        case .custom: candidate = defaults.string(forKey: PreferenceKey.settingsStartupCustomPath)
        }
        guard let candidate, candidate.hasPrefix("/"), DirectoryLister.isDirectory(atPath: candidate) else { return home }
        return candidate
    }
}

/// What double-clicking (or pressing Return on) a single folder does.
nonisolated enum FolderOpenBehavior: String, CaseIterable, Identifiable, Sendable {
    case sameWindow, newTab, newWindow

    var id: String { rawValue }

    var title: String {
        switch self {
        case .sameWindow: String(localized: "Same Window")
        case .newTab: String(localized: "New Tab")
        case .newWindow: String(localized: "New Window")
        }
    }

    static func current(_ defaults: UserDefaults) -> Self {
        defaults.string(forKey: PreferenceKey.settingsOpenFoldersIn).flatMap(Self.init(rawValue:)) ?? .sameWindow
    }
}

/// The folder New Tab shows when no folder is given.
nonisolated enum NewTabLocation: String, CaseIterable, Identifiable, Sendable {
    case currentFolder, startupLocation

    var id: String { rawValue }

    var title: String {
        switch self {
        case .currentFolder: String(localized: "Current Folder")
        case .startupLocation: String(localized: "Startup Location")
        }
    }

    static func current(_ defaults: UserDefaults) -> Self {
        defaults.string(forKey: PreferenceKey.settingsNewTabLocation).flatMap(Self.init(rawValue:)) ?? .currentFolder
    }
}

/// Options for recursive search, read from preferences when a search starts.
nonisolated struct SearchPreferences: Equatable, Sendable {
    static let resultLimits = [100, 500, 1000, 5000]

    var includesHidden = false
    var resultLimit = FileSearch.resultLimit
    var includesPackageContents = true

    init() {}

    init(defaults: UserDefaults) {
        includesHidden = defaults.bool(forKey: PreferenceKey.settingsSearchIncludesHidden)
        let limit = defaults.integer(forKey: PreferenceKey.settingsSearchResultLimit)
        resultLimit = Self.resultLimits.contains(limit) ? limit : FileSearch.resultLimit
        includesPackageContents = defaults.object(forKey: PreferenceKey.settingsSearchPackageContents) as? Bool ?? PreferenceDefaults.searchPackageContents
    }
}

/// Boolean preferences whose default is not `false`, in one place so views and
/// logic agree on it.
nonisolated enum PreferenceDefaults {
    static let searchPackageContents = true
    static let showAdvancedMetadata = true
}
