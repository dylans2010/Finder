import Foundation
import Observation
import OSLog

/// A color Win Finder can tint a folder's symbol with. Stored by name.
nonisolated enum FolderColor: String, Codable, CaseIterable, Sendable {
    case red, orange, yellow, green, mint, teal, cyan, blue, indigo, purple, pink, brown, gray
}

/// How Win Finder presents one folder. It changes nothing on disk.
nonisolated struct FolderCustomization: Codable, Equatable, Sendable {
    /// Shown instead of the folder's name; the folder itself is not renamed.
    var displayName: String?
    var symbol: String?
    var color: FolderColor?
    var details: String?
    /// `FileSort.Key` raw value; nil leaves the window's sort unchanged.
    var sortKey: String?
    var sortAscending = true
    /// `BrowserViewMode` raw value; nil leaves the window's view mode unchanged.
    var viewMode: String?

    static let symbols = [
        "folder", "folder.fill", "folder.circle", "folder.badge.person.crop", "folder.badge.gearshape",
        "tray", "tray.full", "tray.2", "archivebox", "shippingbox",
        "doc", "doc.text", "doc.richtext", "book", "books.vertical",
        "bookmark", "star", "heart", "flag", "tag",
        "paperclip", "photo", "photo.on.rectangle", "film", "music.note",
        "music.note.list", "mic", "camera", "paintbrush", "paintpalette",
        "hammer", "wrench.and.screwdriver", "terminal", "chevron.left.forwardslash.chevron.right", "globe",
        "cloud", "externaldrive", "briefcase", "house", "building.2",
        "graduationcap", "gamecontroller", "cart", "creditcard", "chart.bar",
        "calendar", "envelope", "person.2", "lock", "key",
        "leaf", "airplane", "sparkles",
    ]

    var sort: FileSort? {
        guard let key = sortKey.flatMap(FileSort.Key.init(rawValue:)) else { return nil }
        return FileSort(key: key, ascending: sortAscending)
    }

    /// Whether every field is at its default, i.e. there is nothing to store.
    var isEmpty: Bool { self == FolderCustomization(sortAscending: sortAscending) }

    /// Empty strings become nil so a cleared field falls back to the default.
    var normalized: FolderCustomization {
        var copy = self
        func clean(_ text: String?) -> String? {
            let trimmed = text?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            return trimmed.isEmpty ? nil : trimmed
        }
        copy.displayName = clean(displayName)
        copy.details = clean(details)
        if let symbol, !Self.symbols.contains(symbol) { copy.symbol = nil }
        if copy.sortKey == nil { copy.sortAscending = true }
        return copy
    }
}

/// Win Finder's per-folder presentation, persisted as JSON in Application Support.
/// Entries hold a bookmark as well as the last known path, so a folder that is
/// moved or renamed keeps its customization once the bookmark is resolved again
/// (at load and on Clean Up). Lookups by path never touch the disk.
@Observable
final class FolderCustomizationStore {
    nonisolated struct Entry: Codable, Sendable, Equatable {
        var path: String
        var bookmark: Data
        var customization: FolderCustomization
    }

    private(set) var entries: [String: Entry] = [:]
    private(set) var isLoaded = false
    @ObservationIgnored private let fileURL: URL?
    @ObservationIgnored private var writeTask: Task<Void, Never>?
    @ObservationIgnored private var loadTask: Task<Void, Never>?

    static var defaultFileURL: URL? {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first?
            .appendingPathComponent("Win Finder/FolderCustomizations.json")
    }

    init(fileURL: URL? = FolderCustomizationStore.defaultFileURL) {
        self.fileURL = fileURL
    }

    func customization(for path: String) -> FolderCustomization? {
        entries[Self.key(for: path)]?.customization
    }

    /// Reads the file and re-resolves every bookmark, off the main actor. Runs
    /// once; later calls wait for the first. Changes wait for it too, so they never
    /// replace entries that have not been read yet.
    func load() async {
        if let loadTask { return await loadTask.value }
        let task = Task { await performLoad() }
        loadTask = task
        await task.value
    }

    private func performLoad() async {
        guard let fileURL else { isLoaded = true; return }
        let loaded = await Self.read(fileURL)
        let resolved = await Self.resolve(loaded.entries)
        entries = Dictionary(resolved.map { (Self.key(for: $0.path), $0) }, uniquingKeysWith: { first, _ in first })
        isLoaded = true
        if resolved.count != loaded.entries.count {
            Log.persistence.notice("Dropped \(loaded.entries.count - resolved.count) folder customizations that no longer resolve")
        }
        if resolved != loaded.entries || loaded.needsRewrite { persist() }
    }

    /// Stores a customization for `folder`, or removes it if it is empty.
    func save(_ customization: FolderCustomization, for folder: URL) async throws {
        let customization = customization.normalized
        let key = Self.key(for: folder.path)
        guard !customization.isEmpty else {
            await reset(folder.path)
            return
        }
        let bookmark = try await Self.bookmark(for: folder)
        await load()
        entries[key] = Entry(path: key, bookmark: bookmark, customization: customization)
        persist()
    }

    func reset(_ path: String) async {
        await load()
        guard entries.removeValue(forKey: Self.key(for: path)) != nil else { return }
        persist()
    }

    /// Re-resolves every bookmark, following moved folders and dropping those that
    /// are gone. Returns how many entries were removed.
    @discardableResult
    func cleanUp() async -> Int {
        await load()
        let current = Array(entries.values)
        let resolved = await Self.resolve(current)
        let removed = current.count - resolved.count
        let changed = Set(resolved.map(\.path)) != Set(current.map(\.path)) || removed > 0
        entries = Dictionary(resolved.map { (Self.key(for: $0.path), $0) }, uniquingKeysWith: { first, _ in first })
        if changed { persist() }
        return removed
    }

    /// Waits until pending writes reach the disk.
    func flush() async {
        await writeTask?.value
    }

    // MARK: - Disk

    nonisolated static func key(for path: String) -> String {
        URL(fileURLWithPath: path).standardizedFileURL.path
    }

    private func persist() {
        guard let fileURL else { return }
        let snapshot = entries.values.sorted { $0.path < $1.path }
        let previous = writeTask
        // Chained, so writes land in the order they were made.
        writeTask = Task {
            await previous?.value
            do { try await Self.write(snapshot, to: fileURL) }
            catch { Log.persistence.error("Could not save folder customizations: \(error.localizedDescription)") }
        }
    }

    @concurrent
    private nonisolated static func write(_ entries: [Entry], to fileURL: URL) async throws {
        try FileManager.default.createDirectory(at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        try encoder.encode(entries).write(to: fileURL, options: .atomic)
    }

    /// Decodes entry by entry, so one damaged entry does not lose the others. A file
    /// that cannot be read at all is moved aside rather than overwritten later.
    @concurrent
    nonisolated static func read(_ fileURL: URL) async -> (entries: [Entry], needsRewrite: Bool) {
        guard FileManager.default.fileExists(atPath: fileURL.path) else { return ([], false) }
        do {
            let data = try Data(contentsOf: fileURL)
            let decoded = try JSONDecoder().decode([Failable].self, from: data)
            let entries = decoded.compactMap(\.entry)
            return (entries, entries.count != decoded.count)
        } catch {
            Log.persistence.error("Folder customizations file is unreadable: \(error.localizedDescription)")
            let backup = NameCollision.availableURL(
                forName: fileURL.deletingPathExtension().lastPathComponent + " (unreadable).json",
                in: fileURL.deletingLastPathComponent())
            do { try FileManager.default.moveItem(at: fileURL, to: backup) }
            catch { Log.persistence.error("Could not move the unreadable file aside: \(error.localizedDescription)") }
            return ([], false)
        }
    }

    private nonisolated struct Failable: Decodable {
        let entry: Entry?
        init(from decoder: Decoder) throws { entry = try? Entry(from: decoder) }
    }

    @concurrent
    private nonisolated static func bookmark(for folder: URL) async throws -> Data {
        try folder.bookmarkData(options: [], includingResourceValuesForKeys: nil, relativeTo: nil)
    }

    /// The entries whose bookmarks still resolve to a folder, with updated paths.
    @concurrent
    nonisolated static func resolve(_ entries: [Entry]) async -> [Entry] {
        entries.compactMap { entry in
            var isStale = false
            guard let url = try? URL(resolvingBookmarkData: entry.bookmark, options: [.withoutUI, .withoutMounting],
                                     relativeTo: nil, bookmarkDataIsStale: &isStale),
                  DirectoryLister.isDirectory(atPath: url.path),
                  !url.pathComponents.contains(".Trash") else { return nil }
            var updated = entry
            // Keep the stored spelling (/var vs /private/var) when it is the same folder.
            let stored = URL(fileURLWithPath: entry.path).resolvingSymlinksInPath().path
            if url.resolvingSymlinksInPath().path != stored { updated.path = key(for: url.path) }
            if isStale, let fresh = try? url.bookmarkData(options: [], includingResourceValuesForKeys: nil, relativeTo: nil) {
                updated.bookmark = fresh
            }
            return updated
        }
    }
}
