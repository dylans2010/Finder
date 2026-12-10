import OSLog
import Foundation

/// One-way sync from a source folder to a destination folder. Planning only
/// reads; applying copies new and changed items and moves anything it replaces
/// or removes to the Trash. Hidden items are ignored on both sides.
nonisolated enum FolderSync {
    enum Action: String, Sendable, CaseIterable {
        /// Missing in the destination.
        case copy
        /// Newer or a different size in the source; the old version goes to the Trash.
        case update
        /// Only in the destination; removed (to the Trash) only when asked.
        case remove

        var title: String {
            switch self {
            case .copy: String(localized: "Copy")
            case .update: String(localized: "Update")
            case .remove: String(localized: "Remove")
            }
        }
    }

    struct Item: Identifiable, Sendable, Equatable {
        /// Relative to the source for copies and updates, to the destination for removals.
        let relativePath: String
        let action: Action
        let size: Int64
        let isDirectory: Bool
        var id: String { relativePath + "\u{0}" + action.rawValue }
    }

    struct Plan: Sendable, Equatable {
        var items: [Item] = []

        func items(_ action: Action) -> [Item] { items.filter { $0.action == action } }
        func count(_ action: Action) -> Int { items(action).count }
        func size(_ action: Action) -> Int64 { items(action).reduce(0) { $0 + $1.size } }
    }

    enum SyncError: LocalizedError {
        case overlapping
        case notAFolder(String)

        var errorDescription: String? {
            switch self {
            case .overlapping: String(localized: "A folder can’t be synced with a folder inside it, or with itself.")
            case .notAFolder(let path): String(format: String(localized: "“%@” is not a folder."), path)
            }
        }
    }

    struct Outcome: Sendable {
        var steps: [FileOperationRecord.Step] = []
        var errors: [String] = []
        var completed = 0
        var wasCancelled = false
    }

    /// Files newer by less than this are treated as the same version; FAT and
    /// network volumes round modification times.
    static let timeTolerance: TimeInterval = 2

    // MARK: Planning

    /// Returns nil if cancelled.
    @concurrent
    static func plan(from source: URL, to destination: URL) async throws -> Plan? {
        try computePlan(from: source, to: destination)
    }

    static func computePlan(from source: URL, to destination: URL) throws -> Plan? {
        for url in [source, destination] {
            var isDirectory: ObjCBool = false
            guard FileManager.default.fileExists(atPath: url.path, isDirectory: &isDirectory), isDirectory.boolValue else {
                throw SyncError.notAFolder(url.path)
            }
        }
        let sourceRoot = source.resolvingSymlinksInPath().standardizedFileURL.path
        let destinationRoot = destination.resolvingSymlinksInPath().standardizedFileURL.path
        if sourceRoot == destinationRoot || sourceRoot.hasPrefix(destinationRoot + "/") || destinationRoot.hasPrefix(sourceRoot + "/")
            || sourceRoot == "/" || destinationRoot == "/" {
            throw SyncError.overlapping
        }
        guard let destinationEntries = entries(in: destination) else { return nil }
        guard let sourceEntries = entries(in: source) else { return nil }
        var plan = Plan()
        for (key, entry) in sourceEntries.sorted(by: { $0.value.path < $1.value.path }) {
            if Task.isCancelled { return nil }
            // Children of a folder that is copied or replaced whole are not listed separately.
            if hasAncestor(entry.path, in: sourceEntries, where: { destinationEntries[$0]?.isDirectory != true }) { continue }
            guard let existing = destinationEntries[key] else {
                plan.items.append(Item(relativePath: entry.path, action: .copy, size: entry.isDirectory ? totalSize(under: entry.path, in: sourceEntries) : entry.size, isDirectory: entry.isDirectory))
                continue
            }
            if entry.isDirectory && existing.isDirectory { continue }
            if entry.isDirectory != existing.isDirectory
                || entry.size != existing.size
                || entry.modified.timeIntervalSince(existing.modified) > timeTolerance {
                plan.items.append(Item(relativePath: entry.path, action: .update, size: entry.isDirectory ? totalSize(under: entry.path, in: sourceEntries) : entry.size, isDirectory: entry.isDirectory))
            }
        }
        for (key, entry) in destinationEntries.sorted(by: { $0.value.path < $1.value.path }) where sourceEntries[key] == nil {
            if Task.isCancelled { return nil }
            // Below a folder that is itself removed or replaced.
            if hasAncestor(entry.path, in: destinationEntries, where: { sourceEntries[$0]?.isDirectory != true }) { continue }
            plan.items.append(Item(relativePath: entry.path, action: .remove, size: entry.isDirectory ? totalSize(under: entry.path, in: destinationEntries) : entry.size, isDirectory: entry.isDirectory))
        }
        return plan
    }

    private struct Entry {
        let path: String
        let isDirectory: Bool
        let size: Int64
        let modified: Date
    }

    // Matched case-insensitively, as on the default macOS volumes.
    private static func key(_ relativePath: String) -> String { relativePath.lowercased() }

    private static func hasAncestor(_ path: String, in entries: [String: Entry], where test: (String) -> Bool) -> Bool {
        var components = path.split(separator: "/").dropLast()
        while !components.isEmpty {
            let ancestor = key(components.joined(separator: "/"))
            if entries[ancestor]?.isDirectory == true, test(ancestor) { return true }
            components = components.dropLast()
        }
        return false
    }

    private static func totalSize(under path: String, in entries: [String: Entry]) -> Int64 {
        let prefix = key(path) + "/"
        return entries.reduce(0) { $1.key.hasPrefix(prefix) && !$1.value.isDirectory ? $0 + $1.value.size : $0 }
    }

    /// Every non-hidden item under `root`, by lowercased relative path. Symbolic
    /// links are listed as themselves, never followed.
    private static func entries(in root: URL) -> [String: Entry]? {
        let keys: Set<URLResourceKey> = [.isDirectoryKey, .isSymbolicLinkKey, .fileSizeKey, .contentModificationDateKey]
        guard let enumerator = FileManager.default.enumerator(
            at: root, includingPropertiesForKeys: Array(keys), options: [.skipsHiddenFiles], errorHandler: { _, _ in true }
        ) else { return [:] }
        let resolvedRoot = root.resolvingSymlinksInPath().path
        let prefix = resolvedRoot + "/"
        var entries: [String: Entry] = [:]
        while let url = enumerator.nextObject() as? URL {
            if Task.isCancelled { return nil }
            guard let values = try? url.resourceValues(forKeys: keys) else { continue }
            let path = url.deletingLastPathComponent().resolvingSymlinksInPath().path + "/" + url.lastPathComponent
            guard path.hasPrefix(prefix) else { continue }
            let relative = String(path.dropFirst(prefix.count))
            let isDirectory = values.isDirectory == true && values.isSymbolicLink != true
            entries[key(relative)] = Entry(path: relative, isDirectory: isDirectory, size: Int64(values.fileSize ?? 0),
                                           modified: values.contentModificationDate ?? .distantPast)
        }
        return entries
    }

    // MARK: Applying

    /// Applies `items` in order. Copies are built in a staging folder and moved
    /// into place only when complete; an item being replaced goes to the Trash
    /// just before its new version takes its place. Removals happen only if
    /// `includeRemovals` is true. Stops between items when the task is cancelled.
    @concurrent
    static func apply(_ items: [Item], from source: URL, to destination: URL, includeRemovals: Bool,
                      trash: FileTrash, progress: @escaping @Sendable (Int) -> Void) async -> Outcome {
        let fm = FileManager()
        var outcome = Outcome()
        for item in items where item.action != .remove || includeRemovals {
            if Task.isCancelled {
                outcome.wasCancelled = true
                break
            }
            let target = destination.appendingPathComponent(item.relativePath)
            do {
                switch item.action {
                case .remove:
                    let trashed = try trash.moveToTrash(target)
                    outcome.steps.append(.trashed(original: target, trashedAt: trashed))
                case .copy, .update:
                    let parent = target.deletingLastPathComponent()
                    try fm.createDirectory(at: parent, withIntermediateDirectories: true)
                    let staging = parent.appendingPathComponent(".winfinder-sync-" + UUID().uuidString)
                    try fm.createDirectory(at: staging, withIntermediateDirectories: false)
                    defer {
                        do { try fm.removeItem(at: staging) }
                        catch { Log.fileOperations.error("Could not remove staging folder \(staging.path, privacy: .private): \(error.localizedDescription)") }
                    }
                    let temporary = staging.appendingPathComponent("item")
                    try fm.copyItem(at: source.appendingPathComponent(item.relativePath), to: temporary)
                    var replaced: TrashedItem?
                    if item.action == .update {
                        replaced = TrashedItem(original: target, trashedAt: try trash.moveToTrash(target))
                    }
                    do { try fm.moveItem(at: temporary, to: target) }
                    catch {
                        if let replaced {
                            do { try fm.moveItem(at: replaced.trashedAt, to: replaced.original) }
                            catch { Log.fileOperations.error("Could not restore \(target.path, privacy: .private) from the Trash: \(error.localizedDescription)") }
                        }
                        throw error
                    }
                    if let replaced { outcome.steps.append(.trashed(original: replaced.original, trashedAt: replaced.trashedAt)) }
                    outcome.steps.append(.created(target, trashedAt: nil))
                }
            } catch {
                outcome.errors.append("\(target.path): \(error.localizedDescription)")
            }
            outcome.completed += 1
            progress(outcome.completed)
        }
        return outcome
    }
}
