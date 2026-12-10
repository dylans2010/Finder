import Foundation
import Observation

/// Recently visited folders, shared by every window and persisted in `UserDefaults`.
@Observable
final class RecentLocations {
    static let limit = 10

    private(set) var paths: [String]
    @ObservationIgnored private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        // Stored values come from disk: keep only well-formed absolute paths.
        let stored = defaults.stringArray(forKey: PreferenceKey.recentPaths) ?? []
        paths = Array(stored.filter { $0.hasPrefix("/") }.prefix(Self.limit))
    }

    func record(_ path: String) {
        var updated = paths.filter { $0 != path }
        updated.insert(path, at: 0)
        save(Array(updated.prefix(Self.limit)))
    }

    func remove(_ path: String) {
        save(paths.filter { $0 != path })
    }

    func removeAll() {
        save([])
    }

    /// Recents that currently exist. Entries on ejected volumes stay stored and
    /// reappear when the volume returns.
    var existingPaths: [String] {
        paths.filter(DirectoryLister.isDirectory(atPath:))
    }

    private func save(_ newPaths: [String]) {
        paths = newPaths
        defaults.set(newPaths, forKey: PreferenceKey.recentPaths)
    }
}
