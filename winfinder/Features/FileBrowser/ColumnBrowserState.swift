import Foundation
import Observation
import OSLog

/// The column view's state: the selection trail and a listing of each column's
/// folder. The window's model follows the focused column (its folder becomes the
/// current folder and its selection the model's selection), so every command,
/// the path bar and the status bar act on what the user is looking at.
@Observable
final class ColumnBrowserState {
    struct Listing {
        var items: [FileItem] = []
        var isLoaded = false
        var failure: String?
    }

    private(set) var trail: ColumnTrail
    private(set) var listings: [String: Listing] = [:]
    /// The column that has keyboard focus and drives the window's model.
    private(set) var focusedColumn = 0

    @ObservationIgnored private let model: FileExplorerModel
    @ObservationIgnored private var watchers: [String: DirectoryWatcher] = [:]
    @ObservationIgnored private var loadTasks: [String: Task<Void, Never>] = [:]
    @ObservationIgnored private var generations: [String: Int] = [:]

    init(model: FileExplorerModel) {
        self.model = model
        trail = ColumnTrail(root: model.currentURL)
    }

    var folders: [URL] { trail.folders }

    func listing(for folder: URL) -> Listing { listings[folder.standardizedFileURL.path] ?? Listing() }

    /// Whether `item` in `column` is drawn as selected.
    func isSelected(_ item: FileItem, inColumn column: Int) -> Bool {
        if column == focusedColumn, isModelFollowingFocus {
            return model.selection.contains(item.url)
        }
        return trail.selection(inColumn: column)?.url == item.url
    }

    /// The items the keyboard and Quick Look act on.
    var focusedItems: [FileItem] {
        if isModelFollowingFocus, model.selection.count > 1 {
            return listing(for: folders[focusedColumn]).items.filter { model.selection.contains($0.url) }
        }
        return trail.selection(inColumn: focusedColumn).map { [$0] } ?? []
    }

    private var isModelFollowingFocus: Bool {
        folders.indices.contains(focusedColumn) && model.currentURL.standardizedFileURL.path == folders[focusedColumn].path
    }

    // MARK: Lifecycle

    func start() {
        syncWithModelLocation()
        if let url = model.selection.first, model.selection.count == 1,
           let item = model.displayed.first(where: { $0.url == url }) {
            trail.select(item, inColumn: focusedColumn)
        }
        refreshListings()
    }

    func stop() {
        loadTasks.values.forEach { $0.cancel() }
        loadTasks = [:]
        watchers = [:]
    }

    // MARK: Following the model

    /// The window navigated (sidebar, Back, path bar…). A folder on the trail
    /// focuses its column; anywhere else starts a new trail there.
    func syncWithModelLocation() {
        if let column = trail.column(listing: model.currentPath) {
            focusedColumn = column
            if let selected = trail.selection(inColumn: column) {
                model.selection = [selected.url]
            }
        } else {
            trail.reset(to: model.currentURL)
            focusedColumn = 0
            refreshListings()
        }
    }

    /// The model reloaded or changed its selection (a create, rename, paste,
    /// Select All, or an item that disappeared): mirror that in the focused column.
    func syncWithModelContents() {
        guard isModelFollowingFocus, !model.isLoading, !model.isShowingSearchResults else { return }
        let folder = folders[focusedColumn]
        listings[folder.path] = Listing(items: model.displayed, isLoaded: true)
        trail.update(column: focusedColumn, listing: model.displayed)
        let selection = model.selection
        if selection.count == 1, let url = selection.first,
           trail.selection(inColumn: focusedColumn)?.url != url,
           let item = model.displayed.first(where: { $0.url == url }) {
            trail.select(item, inColumn: focusedColumn)
        } else if selection.isEmpty {
            trail.clearSelection(fromColumn: focusedColumn)
        }
        refreshListings()
    }

    /// Sorting or hidden-file visibility changed.
    func reloadAll() {
        listings = [:]
        watchers = [:]
        refreshListings()
    }

    // MARK: User actions

    func select(_ item: FileItem, inColumn column: Int) {
        trail.select(item, inColumn: column)
        focusedColumn = column
        updateModel()
        refreshListings()
    }

    /// A click on a column's empty area: focus it with nothing selected.
    func focusEmpty(column: Int) {
        guard folders.indices.contains(column) else { return }
        trail.clearSelection(fromColumn: column)
        focusedColumn = column
        updateModel()
        refreshListings()
    }

    /// Double-clicking a folder makes it the window's folder and the first column.
    func enter(_ folder: FileItem) {
        trail.reset(to: folder.url)
        focusedColumn = 0
        refreshListings()
        model.navigate(to: folder.url.standardizedFileURL.path)
    }

    func moveSelection(by offset: Int) -> Bool {
        let items = listing(for: folders[focusedColumn]).items
        let current = trail.selection(inColumn: focusedColumn).flatMap { selected in
            items.firstIndex { $0.url == selected.url }
        }
        guard let next = GridNavigation.index(moving: offset, from: current, count: items.count) else { return false }
        select(items[next], inColumn: focusedColumn)
        return true
    }

    /// Right arrow: into the selected folder, selecting its first item.
    func moveIntoSelection() -> Bool {
        guard let selected = trail.selection(inColumn: focusedColumn), selected.isDirectory,
              let first = listing(for: selected.url).items.first else { return false }
        select(first, inColumn: focusedColumn + 1)
        return true
    }

    /// Left arrow: back to the previous column, keeping its folder selected.
    func moveBack() -> Bool {
        guard focusedColumn > 0 else { return false }
        trail.clearSelection(fromColumn: focusedColumn)
        focusedColumn -= 1
        updateModel()
        refreshListings()
        return true
    }

    private func updateModel() {
        let folder = folders[focusedColumn]
        if model.currentURL.standardizedFileURL.path != folder.path, !model.navigate(to: folder.path) {
            model.report(String(format: String(localized: "The folder “%@” is no longer available."), folder.lastPathComponent))
            return
        }
        model.selection = trail.selection(inColumn: focusedColumn).map { [$0.url] } ?? []
    }

    // MARK: Listing

    /// Lists and watches each folder on the trail, and forgets the rest.
    private func refreshListings() {
        let paths = Set(folders.map(\.path))
        for path in Array(listings.keys) where !paths.contains(path) { listings[path] = nil }
        for path in Array(watchers.keys) where !paths.contains(path) { watchers[path] = nil }
        for (path, task) in loadTasks where !paths.contains(path) {
            task.cancel()
            loadTasks[path] = nil
        }
        for path in paths {
            if watchers[path] == nil {
                watchers[path] = DirectoryWatcher(path: path) { [weak self] in self?.load(path) }
            }
            if listings[path] == nil, loadTasks[path] == nil { load(path) }
        }
    }

    private func load(_ path: String) {
        let generation = (generations[path] ?? 0) + 1
        generations[path] = generation
        let includingHidden = model.showsHiddenFiles
        let sort = model.sort
        loadTasks[path]?.cancel()
        loadTasks[path] = Task { [weak self] in
            let listing: Listing
            do {
                let items = try await DirectoryLister.contents(of: URL(fileURLWithPath: path), includingHidden: includingHidden)
                listing = Listing(items: items.sorted(by: sort.areInIncreasingOrder), isLoaded: true)
            } catch is CancellationError {
                return
            } catch {
                Log.fileSystem.error("Could not list column \(path, privacy: .private): \(error.localizedDescription)")
                listing = Listing(isLoaded: true, failure: error.localizedDescription)
            }
            guard let self, !Task.isCancelled, self.generations[path] == generation else { return }
            self.loadTasks[path] = nil
            self.apply(listing, to: path)
        }
    }

    private func apply(_ listing: Listing, to path: String) {
        guard let column = trail.column(listing: path) else { return }
        listings[path] = listing
        let before = trail
        trail.update(column: column, listing: listing.items)
        if trail.selections.map(\.url) != before.selections.map(\.url) {
            // The focused item may have been removed from under the cursor.
            if focusedColumn >= folders.count { focusedColumn = folders.count - 1 }
            updateModel()
            refreshListings()
        }
    }
}
