import Foundation

/// Recursive folder sizes, keyed by path and modification date so a folder whose
/// contents changed is measured again. Bounded: the least recently used entries
/// are evicted first.
final class FolderSizeCache {
    static let shared = FolderSizeCache()

    private struct Key: Hashable {
        let path: String
        let modified: Date
    }

    let capacity: Int
    private var sizes: [Key: Int64] = [:]
    /// Least recently used first.
    private var order: [Key] = []

    init(capacity: Int = 1000) {
        self.capacity = max(1, capacity)
    }

    var count: Int { sizes.count }

    func size(forPath path: String, modified: Date) -> Int64? {
        let key = Key(path: path, modified: modified)
        guard let size = sizes[key] else { return nil }
        touch(key)
        return size
    }

    func store(_ size: Int64, forPath path: String, modified: Date) {
        let key = Key(path: path, modified: modified)
        // A newer date for the same folder replaces the outdated entry.
        if let stale = order.first(where: { $0.path == path && $0 != key }) {
            sizes[stale] = nil
            order.removeAll { $0 == stale }
        }
        sizes[key] = size
        touch(key)
        while order.count > capacity {
            sizes[order.removeFirst()] = nil
        }
    }

    private func touch(_ key: Key) {
        if let index = order.firstIndex(of: key) { order.remove(at: index) }
        order.append(key)
    }
}

/// Measures the folders shown in a file list one at a time, off the main actor,
/// and reports each result. Starting again (new rows, navigation) or disabling
/// cancels whatever was in flight.
final class FolderSizeLoader {
    private let cache: FolderSizeCache
    private var task: Task<Void, Never>?
    private var folders: [FileItem] = []
    private(set) var isEnabled = false
    /// Called with each folder whose size became available.
    var onSize: ((URL) -> Void)?

    init(cache: FolderSizeCache = .shared) {
        self.cache = cache
    }

    func size(of item: FileItem) -> Int64? {
        cache.size(forPath: item.url.path, modified: item.modificationDate)
    }

    /// Text for a folder's Size cell.
    func text(for item: FileItem) -> String {
        guard isEnabled else { return "" }
        guard let size = size(of: item) else { return "…" }
        return ByteCountFormatter.string(fromByteCount: size, countStyle: .file)
    }

    /// Restarts measuring for `rows`. Returns true when the enabled state changed,
    /// so every Size cell needs redrawing.
    @discardableResult
    func update(rows: [FileItem], enabled: Bool) -> Bool {
        let toggled = enabled != isEnabled
        let newFolders = enabled ? rows.filter(\.isDirectory) : []
        guard toggled || newFolders != folders else { return false }
        isEnabled = enabled
        folders = newFolders
        task?.cancel()
        task = nil
        let pending = newFolders.filter { size(of: $0) == nil }
        guard !pending.isEmpty else { return toggled }
        let cache = cache
        task = Task { [weak self] in
            for folder in pending {
                guard let statistics = await FolderStatistics.compute(for: folder.url), !Task.isCancelled else { return }
                cache.store(statistics.totalSize, forPath: folder.url.path, modified: folder.modificationDate)
                self?.onSize?(folder.url)
            }
        }
        return toggled
    }

    func cancel() {
        task?.cancel()
        task = nil
        folders = []
    }

    /// Waits for the current measuring pass; for tests.
    func waitUntilIdle() async {
        await task?.value
    }
}
