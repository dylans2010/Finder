import Foundation
import Observation

/// Folders the user added to the sidebar, in the order they were added.
@Observable
final class FavoriteFolders {
    private(set) var paths: [String]
    @ObservationIgnored private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        paths = (defaults.stringArray(forKey: PreferenceKey.favoriteFolders) ?? []).filter { $0.hasPrefix("/") }
    }

    func contains(_ path: String) -> Bool { paths.contains(path) }

    func add(_ path: String) {
        guard !paths.contains(path) else { return }
        save(paths + [path])
    }

    func remove(_ path: String) {
        save(paths.filter { $0 != path })
    }

    func move(fromOffsets source: IndexSet, toOffset destination: Int) {
        var updated = paths
        let moving = source.map { updated[$0] }
        // Remove from the back so earlier indexes stay valid.
        for index in source.sorted(by: >) { updated.remove(at: index) }
        let insertion = destination - source.filter { $0 < destination }.count
        updated.insert(contentsOf: moving, at: insertion)
        save(updated)
    }

    private func save(_ newPaths: [String]) {
        paths = newPaths
        defaults.set(newPaths, forKey: PreferenceKey.favoriteFolders)
    }
}
