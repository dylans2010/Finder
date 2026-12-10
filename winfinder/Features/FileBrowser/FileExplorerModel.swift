import OSLog
import AppKit
import OSLog
import Observation

/// Per-window browsing state: the current folder, its contents, search, selection
/// and in-flight file operations. Blocking filesystem work runs off the main actor;
/// results are applied here only if they are still current.
@Observable
final class FileExplorerModel {
    // MARK: Location and contents

    private(set) var currentPath: String
    private(set) var items: [FileItem] = []
    /// What the file list shows: folder contents or search results, sorted.
    private(set) var displayed: [FileItem] = []
    private(set) var isLoading = false
    /// Why the current folder could not be read, if it could not.
    private(set) var loadFailure: FolderLoadFailure?
    /// Whether dot-files and other hidden items are listed and searched.
    var showsHiddenFiles = false {
        didSet {
            guard showsHiddenFiles != oldValue else { return }
            reload()
        }
    }
    private(set) var history = NavigationHistory()
    /// The saved search being shown instead of a folder's own contents, if any.
    private(set) var smartFolder: SmartFolder?

    var canGoBack: Bool { history.canGoBack }
    var canGoForward: Bool { history.canGoForward }
    var canGoUp: Bool { currentPath != "/" }
    var currentURL: URL { URL(fileURLWithPath: currentPath) }

    // MARK: Search and sorting

    var searchText = "" {
        didSet { if searchText != oldValue { scheduleSearch(preserveResults: false) } }
    }
    private(set) var searchResults: [FileItem] = []
    private(set) var isSearching = false
    private(set) var searchIsTruncated = false
    var sort = FileSort() {
        didSet { if sort != oldValue { updateDisplayed() } }
    }

    private var query: String { searchText.trimmingCharacters(in: .whitespaces) }
    /// Queries shorter than this filter the current folder instead of recursing.
    private static let recursiveSearchMinimumLength = 2
    var isShowingSearchResults: Bool { !query.isEmpty }

    // MARK: Selection

    var selection: Set<URL> = []
    /// Selected once it appears in the list (after a create, rename, paste…).
    var pendingSelectURL: URL?
    /// Row the file list should scroll to; cleared by the list once handled.
    private(set) var revealRequest: URL?

    var selectedItems: [FileItem] { displayed.filter { selection.contains($0.url) } }

    // MARK: Operations

    var operationError: String?
    private(set) var isCompressing = false
    private(set) var isTransferring = false
    private(set) var transferCompleted = 0
    private(set) var transferTotal = 0

    @ObservationIgnored private let recents: RecentLocations?
    @ObservationIgnored private let permissions: PermissionsStore?
    @ObservationIgnored private let clipboard: FileClipboard
    /// Where search options are read from; tests pass in-memory defaults.
    @ObservationIgnored private let preferences: UserDefaults
    @ObservationIgnored private var watcher: DirectoryWatcher?
    @ObservationIgnored private var isWatching = false
    @ObservationIgnored private var loadTask: Task<Void, Never>?
    @ObservationIgnored private var loadGeneration = 0
    @ObservationIgnored private var searchTask: Task<Void, Never>?
    @ObservationIgnored private var transferTask: Task<Void, Never>?
    @ObservationIgnored private var compressionTask: Task<Void, Never>?

    init(startPath: String = FileManager.default.homeDirectoryForCurrentUser.path,
         recents: RecentLocations? = nil,
         permissions: PermissionsStore? = nil,
         clipboard: FileClipboard = .shared,
         preferences: UserDefaults = .standard) {
        currentPath = startPath
        self.preferences = preferences
        self.recents = recents
        self.permissions = permissions
        self.clipboard = clipboard
    }

    deinit {
        loadTask?.cancel()
        searchTask?.cancel()
    }

    /// Begins live operation: loads the folder and watches it for changes.
    func start(restoring path: String? = nil) {
        guard !isWatching else { return }
        isWatching = true
        if let path, DirectoryLister.isDirectory(atPath: path) { currentPath = path }
        watch(currentPath)
        reload()
    }

    /// Stops background work when the window closes.
    func stop() {
        isWatching = false
        watcher = nil
        loadTask?.cancel()
        searchTask?.cancel()
    }

    // MARK: - Directory

    /// Re-reads the current folder in the background.
    func reload() {
        loadGeneration += 1
        let generation = loadGeneration
        let path = currentPath
        let includingHidden = showsHiddenFiles
        isLoading = true
        loadTask?.cancel()
        if let smartFolder {
            loadTask = Task { [weak self] in
                let result = await smartFolder.search()
                guard let self, let result, generation == self.loadGeneration else { return }
                self.isLoading = false
                self.loadFailure = nil
                self.items = result.items
                self.searchIsTruncated = result.isTruncated
                self.selection.formIntersection(result.items.map(\.url))
                self.updateDisplayed()
            }
            return
        }
        loadTask = Task { [weak self] in
            let result: Result<[FileItem], Error>
            do { result = .success(try await DirectoryLister.contents(of: URL(fileURLWithPath: path), includingHidden: includingHidden)) }
            catch { result = .failure(error) }
            guard let self, generation == self.loadGeneration else { return }
            self.applyLoad(result, path: path)
        }
    }

    /// Reloads and waits until the new contents are applied.
    func refresh() async {
        reload()
        await loadTask?.value
    }

    private func applyLoad(_ result: Result<[FileItem], Error>, path: String) {
        isLoading = false
        switch result {
        case .success(let contents):
            items = contents
            loadFailure = nil
        case .failure(let error):
            items = []
            if !DirectoryLister.isDirectory(atPath: path) {
                // The folder vanished (deleted, ejected, share dropped): fall back.
                let fallback = DirectoryLister.nearestExistingDirectory(from: path)
                if fallback != path {
                    Log.fileSystem.notice("Current folder disappeared; moving to nearest ancestor")
                    show(fallback)
                    return
                }
            }
            loadFailure = FolderLoadFailure(error: error)
            Log.fileSystem.error("Could not read folder \(path, privacy: .private): \(error.localizedDescription)")
        }
        permissions?.noteAccess(to: path, failure: loadFailure)
        // Keep recursive selections only while their files still exist.
        if isShowingSearchResults {
            selection = selection.filter { FileManager.default.fileExists(atPath: $0.path) }
            scheduleSearch(preserveResults: true)
        } else {
            selection.formIntersection(items.map(\.url))
        }
        updateDisplayed()
    }

    private func updateDisplayed() {
        let candidates: [FileItem]
        if query.isEmpty {
            candidates = items
        } else if smartFolder != nil || query.count < Self.recursiveSearchMinimumLength, let pattern = SearchPattern(query) {
            candidates = items.filter { pattern.matches($0.name) }
        } else {
            candidates = searchResults
        }
        // The same ordering applies to folder contents and search results.
        let sorted = candidates.sorted(by: sort.areInIncreasingOrder)
        if sorted != displayed { displayed = sorted }
        applyPendingSelection()
    }

    private func applyPendingSelection() {
        guard let pending = pendingSelectURL, let url = listedURLs(matching: [pending]).first else { return }
        pendingSelectURL = nil
        selection = [url]
        revealRequest = url
    }

    /// The listed items that refer to the same files as `urls`. URLs are compared by
    /// resolved path: a listing can spell a path differently from the URL an
    /// operation produced (/tmp vs /private/tmp, trailing slash on folders).
    private func listedURLs(matching urls: [URL]) -> Set<URL> {
        let names = Set(urls.map(\.lastPathComponent))
        let wanted = Set(urls.map { $0.resolvingSymlinksInPath().path })
        return Set(displayed.lazy.map(\.url).filter {
            names.contains($0.lastPathComponent) && wanted.contains($0.resolvingSymlinksInPath().path)
        })
    }

    func clearRevealRequest() { revealRequest = nil }

    // MARK: - Search

    private func scheduleSearch(preserveResults: Bool) {
        searchTask?.cancel()
        let query = query
        // A smart folder's results are filtered in place, never searched recursively again.
        guard smartFolder == nil else {
            isSearching = false
            if !preserveResults { updateDisplayed() }
            return
        }
        guard query.count >= Self.recursiveSearchMinimumLength else {
            searchResults = []
            searchIsTruncated = false
            isSearching = false
            if !preserveResults { updateDisplayed() }
            return
        }
        isSearching = true
        if !preserveResults {
            searchResults = []
            searchIsTruncated = false
            selection = []
            updateDisplayed()
        }
        let base = currentURL
        let options = SearchPreferences(defaults: preferences)
        // Hidden files that are shown are always searched; the setting adds them otherwise.
        let includingHidden = showsHiddenFiles || options.includesHidden
        searchTask = Task { [weak self] in
            // Debounce typing; a newer query cancels this task before it starts work.
            do { try await Task.sleep(for: .milliseconds(200)) } catch { return }
            guard let outcome = await FileSearch.run(query: query, in: base, includingHidden: includingHidden,
                                                     limit: options.resultLimit,
                                                     includingPackageContents: options.includesPackageContents),
                  let self, !Task.isCancelled else { return }
            self.searchResults = outcome.items
            self.searchIsTruncated = outcome.isTruncated
            self.selection.formIntersection(outcome.items.map(\.url))
            self.isSearching = false
            self.updateDisplayed()
        }
    }

    // MARK: - Navigation

    @discardableResult
    func navigate(to path: String) -> Bool {
        guard path != currentPath || smartFolder != nil else { return true }
        guard DirectoryLister.isDirectory(atPath: path) else { return false }
        // Leaving a smart folder: Back returns to where it was opened from, which
        // was recorded when it was shown, not to the smart folder's search root.
        if smartFolder == nil { history.recordVisit(leaving: currentPath) }
        show(path)
        return true
    }

    func navigateUp() {
        let parent = currentURL.deletingLastPathComponent().path
        guard parent != currentPath else { return }
        navigate(to: parent)
    }

    func navigateBack() {
        if let path = history.goBack(from: currentPath, isValid: DirectoryLister.isDirectory(atPath:)) {
            show(path)
        }
    }

    func navigateForward() {
        if let path = history.goForward(from: currentPath, isValid: DirectoryLister.isDirectory(atPath:)) {
            show(path)
        }
    }

    /// Shows a smart folder's matches. Navigating anywhere leaves it.
    func show(_ folder: SmartFolder) {
        guard DirectoryLister.isDirectory(atPath: folder.rootPath) else {
            report(String(format: String(localized: "The folder “%@” searches no longer exists."), folder.name))
            return
        }
        history.recordVisit(leaving: currentPath)
        show(folder.rootPath, smartFolder: folder)
    }

    private func show(_ path: String, smartFolder newSmartFolder: SmartFolder? = nil) {
        smartFolder = newSmartFolder
        if newSmartFolder != nil { searchText = "" }
        selection = []
        pendingSelectURL = nil
        searchResults = []
        searchIsTruncated = false
        items = []
        displayed = []
        loadFailure = nil
        currentPath = path
        if newSmartFolder == nil { recents?.record(path) }
        if isWatching { watch(path) }
        reload()
    }

    private func watch(_ path: String) {
        watcher = DirectoryWatcher(path: path) { [weak self] in self?.reload() }
        if watcher == nil {
            Log.fileSystem.error("Could not watch \(path, privacy: .private) for changes")
        }
    }

    func open(_ item: FileItem) {
        if item.isDirectory {
            navigate(to: item.url.path)
        } else if !NSWorkspace.shared.open(item.url) {
            reportError(CocoaError(.fileReadUnknown), path: item.url.path)
        }
    }

    func open(_ item: FileItem, with applicationURL: URL) {
        NSWorkspace.shared.open([item.url], withApplicationAt: applicationURL,
                                configuration: NSWorkspace.OpenConfiguration()) { [weak self] _, error in
            guard let error else { return }
            let message = "\(item.url.path): \(error.localizedDescription)"
            Task { @MainActor [weak self] in self?.report(message) }
        }
    }

    // MARK: - Errors

    func reportError(_ error: Error, path: String) {
        report("\(path): \(error.localizedDescription)")
    }

    func report(_ message: String) {
        Log.fileOperations.error("\(message, privacy: .private)")
        operationError = [operationError, message].compactMap { $0 }.joined(separator: "\n")
    }

    // MARK: - Clipboard

    func copy(_ items: [FileItem], pasteboard: NSPasteboard = .general) {
        guard !items.isEmpty else { return }
        clipboard.copy(items.map(\.url), to: pasteboard)
    }

    func cut(_ items: [FileItem], pasteboard: NSPasteboard = .general) {
        guard !items.isEmpty else { return }
        clipboard.cut(items.map(\.url), to: pasteboard)
    }

    func canPaste(pasteboard: NSPasteboard = .general) -> Bool {
        !isTransferring && clipboard.canPaste(from: pasteboard)
    }

    func paste(pasteboard: NSPasteboard = .general) {
        guard !isTransferring else { return }
        do {
            guard let request = try clipboard.beginPaste(from: pasteboard) else { return }
            let clipboard = clipboard
            beginTransfer(request.urls, destination: currentURL, moving: request.moving) { result in
                clipboard.finishPaste(request, result: result, pasteboard: pasteboard)
            }
        } catch {
            report(error.localizedDescription)
        }
    }

    // MARK: - Transfers

    /// Moves (or copies) files into `destinationPath`, e.g. for drag and drop.
    func moveFiles(_ urls: [URL], to destinationPath: String, copy: Bool) {
        beginTransfer(urls, destination: URL(fileURLWithPath: destinationPath),
                      moving: copy ? [] : Set(urls))
    }

    func cancelTransfer() {
        transferTask?.cancel()
    }

    private func beginTransfer(_ urls: [URL], destination: URL, moving: Set<URL>,
                               completion: ((FileTransferResult) -> Void)? = nil) {
        guard !urls.isEmpty, !isTransferring else { return }
        var seen = Set<URL>()
        let sources = urls.filter { seen.insert($0).inserted }
        isTransferring = true
        transferCompleted = 0
        transferTotal = sources.count
        transferTask = Task { [weak self] in
            let result = await FileTransferWorker.run(sources, destination: destination, moving: moving) { [weak self] count in
                Task { @MainActor [weak self] in
                    guard let self else { return }
                    self.transferCompleted = max(self.transferCompleted, count)
                }
            }
            completion?(result)
            guard let self else { return }
            self.transferCompleted = result.processedCount
            result.errors.forEach(self.report)
            await self.refresh()
            if self.currentURL.standardizedFileURL == destination.standardizedFileURL, !self.isShowingSearchResults {
                self.selection = self.listedURLs(matching: Array(result.destinations.values))
            }
            self.isTransferring = false
        }
    }

    // MARK: - File operations

    /// Moves items to the Trash.
    func delete(_ items: [FileItem]) {
        performInBackground(on: items.map(\.url)) { url in
            try FileManager.default.trashItem(at: url, resultingItemURL: nil)
        }
    }

    func deletePermanently(_ items: [FileItem]) {
        performInBackground(on: items.map(\.url)) { url in
            try FileManager.default.removeItem(at: url)
        }
    }

    /// Runs a per-file operation off the main actor, reporting each failure.
    private func performInBackground(on urls: [URL], operation: @escaping @Sendable (URL) throws -> Void) {
        guard !urls.isEmpty else { return }
        Task { [weak self] in
            let failures = await Self.run(operation, on: urls)
            guard let self else { return }
            failures.forEach(self.report)
            self.reload()
        }
    }

    @concurrent
    private nonisolated static func run(_ operation: @Sendable (URL) throws -> Void, on urls: [URL]) async -> [String] {
        urls.compactMap { url in
            do { try operation(url); return nil }
            catch { return "\(url.path): \(error.localizedDescription)" }
        }
    }

    /// Renames in place. An existing item with the new name is never replaced.
    func rename(_ item: FileItem, to newName: String) {
        guard newName != item.name else { return }
        do {
            try FileOperationError.validate(fileName: newName)
            let destination = item.url.deletingLastPathComponent().appendingPathComponent(newName)
            try FileManager.default.moveItem(at: item.url, to: destination)
            pendingSelectURL = destination
        } catch {
            reportError(error, path: item.url.path)
        }
        reload()
    }

    func createFolder(named name: String) {
        create(name: name) { try FileManager.default.createDirectory(at: $0, withIntermediateDirectories: false) }
    }

    func createFile(named name: String, contents: Data = Data()) {
        create(name: name) { try contents.write(to: $0, options: .withoutOverwriting) }
    }

    /// Copies the items next to themselves under a free name.
    func duplicate(_ items: [FileItem]) {
        guard let first = items.first else { return }
        moveFiles(items.map(\.url), to: first.url.deletingLastPathComponent().path, copy: true)
    }

    /// Creates a symbolic link to the item beside it.
    func createSymbolicLink(to item: FileItem) {
        let directory = item.url.deletingLastPathComponent()
        let link = NameCollision.availableURL(forName: item.name + " link", in: directory)
        do {
            try FileManager.default.createSymbolicLink(at: link, withDestinationURL: item.url)
            pendingSelectURL = link
        } catch {
            reportError(error, path: item.url.path)
        }
        reload()
    }

    /// Creates a Finder alias to the item beside it.
    func createAlias(to item: FileItem) {
        let directory = item.url.deletingLastPathComponent()
        let alias = NameCollision.availableURL(forName: item.name + " alias", in: directory)
        do {
            let bookmark = try item.url.bookmarkData(options: .suitableForBookmarkFile,
                                                     includingResourceValuesForKeys: nil, relativeTo: nil)
            try URL.writeBookmarkData(bookmark, to: alias)
            pendingSelectURL = alias
        } catch {
            reportError(error, path: item.url.path)
        }
        reload()
    }

    /// Changes the POSIX permission bits (e.g. 0o644) of an item.
    func setPermissions(_ mode: Int, of url: URL) {
        do { try FileManager.default.setAttributes([.posixPermissions: mode & 0o7777], ofItemAtPath: url.path) }
        catch { reportError(error, path: url.path) }
    }

    /// Sorts loose files into subfolders according to an approved plan.
    func organize(_ moves: [FolderOrganizer.Move]) {
        let directory = currentURL
        Task { [weak self] in
            let failures = await FolderOrganizer.apply(moves, in: directory)
            guard let self else { return }
            failures.forEach { self.report($0) }
            self.reload()
        }
    }

    func applyBatchRename(_ changes: [BatchRename.Change]) {
        BatchRename.apply(changes).forEach { report($0) }
        selection = []
        reload()
    }

    func extract(_ item: FileItem) {
        Task { [weak self] in
            do {
                let folder = try await ArchiveBuilder.extractZip(item.url)
                self?.pendingSelectURL = folder
            } catch {
                self?.reportError(error, path: item.url.path)
            }
            self?.reload()
        }
    }

    private func create(name: String, using make: (URL) throws -> Void) {
        do {
            try FileOperationError.validate(fileName: name)
            let url = NameCollision.availableURL(forName: name, in: currentURL, firstSuffix: 2)
            do { try make(url) }
            catch { reportError(error, path: url.path); return }
            pendingSelectURL = url
            reload()
        } catch {
            report(error.localizedDescription)
        }
    }

    // MARK: - Compression

    func compress(_ items: [FileItem]) {
        guard !items.isEmpty, !isCompressing else { return }
        let destination = currentURL.standardizedFileURL
        let prefix = destination.path == "/" ? "/" : destination.path + "/"
        var relativePaths: [String] = []
        for item in items {
            let path = item.url.standardizedFileURL.path
            guard path.hasPrefix(prefix), path != destination.path else {
                reportError(FileOperationError.outsideCurrentFolder, path: item.url.path)
                return
            }
            relativePaths.append("./" + path.dropFirst(prefix.count))
        }
        let baseName = items.count == 1
            ? items[0].url.deletingPathExtension().lastPathComponent
            : String(localized: "Archive")
        let output = NameCollision.availableURL(forName: baseName + ".zip", in: destination)
        isCompressing = true
        compressionTask = Task { [weak self] in
            var failure: Error?
            do { try await ArchiveBuilder.createZip(of: relativePaths, in: destination, at: output) }
            catch { failure = error }
            guard let self else { return }
            if let failure {
                if !(failure is CancellationError) { self.reportError(failure, path: output.path) }
            } else if self.currentURL.standardizedFileURL == destination {
                self.pendingSelectURL = output
            }
            await self.refresh()
            self.isCompressing = false
        }
    }

    func cancelCompression() {
        compressionTask?.cancel()
    }
}
