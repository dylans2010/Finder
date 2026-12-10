import Foundation
import Observation
import OSLog

/// A saved search: every item under `rootPath` that satisfies all the rules.
/// It lists real files where they are; nothing is copied or moved.
nonisolated struct SmartFolder: Codable, Identifiable, Hashable, Sendable {
    enum ItemKind: String, Codable, CaseIterable, Sendable {
        case any, files, folders
    }

    var id = UUID()
    var name: String
    var rootPath: String
    var kind = ItemKind.any
    /// Case-insensitive text the name must contain; empty matches every name.
    var nameContains = ""
    /// Comma-separated extensions; empty matches every extension.
    var extensions = ""
    /// 0 means no minimum.
    var minimumSizeMB = 0
    /// 0 means any date.
    var modifiedWithinDays = 0
    /// A Finder tag the item must carry; empty means no tag requirement.
    var tag = ""
    var includeHidden = false

    static let resourceKeys: Set<URLResourceKey> = FileItem.resourceKeys.union([.tagNamesKey])

    private var extensionList: [String] {
        extensions.split(separator: ",").map { $0.trimmingCharacters(in: CharacterSet(charactersIn: " .")).lowercased() }
            .filter { !$0.isEmpty }
    }

    /// Whether an item with these attributes satisfies every rule.
    func matches(name: String, isDirectory: Bool, size: Int64, modified: Date, tags: [String], now: Date = Date()) -> Bool {
        switch kind {
        case .any: break
        case .files: if isDirectory { return false }
        case .folders: if !isDirectory { return false }
        }
        let text = nameContains.trimmingCharacters(in: .whitespaces)
        if !text.isEmpty, !name.localizedCaseInsensitiveContains(text) { return false }
        let wanted = extensionList
        if !wanted.isEmpty, !wanted.contains((name as NSString).pathExtension.lowercased()) { return false }
        if minimumSizeMB > 0, isDirectory || size < Int64(minimumSizeMB) * 1024 * 1024 { return false }
        if modifiedWithinDays > 0, now.timeIntervalSince(modified) > Double(modifiedWithinDays) * 86400 { return false }
        let requiredTag = tag.trimmingCharacters(in: .whitespaces)
        if !requiredTag.isEmpty, !tags.contains(where: { $0.caseInsensitiveCompare(requiredTag) == .orderedSame }) { return false }
        return true
    }

    static let resultLimit = 2000

    /// Evaluates the rules against the filesystem, off the caller's actor.
    /// Returns nil if cancelled. Results are capped at `resultLimit`.
    @concurrent
    func search() async -> (items: [FileItem], isTruncated: Bool)? {
        let root = URL(fileURLWithPath: rootPath)
        guard let enumerator = FileManager.default.enumerator(
            at: root, includingPropertiesForKeys: Array(Self.resourceKeys),
            options: includeHidden ? [] : [.skipsHiddenFiles], errorHandler: { _, _ in true }
        ) else { return ([], false) }
        // The enumerator may report resolved paths (/private/var for /var), so compare resolved forms.
        let resolvedRoot = root.resolvingSymlinksInPath().path
        let prefix = resolvedRoot == "/" ? "/" : resolvedRoot + "/"
        var items: [FileItem] = []
        while let url = enumerator.nextObject() as? URL {
            if Task.isCancelled { return nil }
            guard let values = try? url.resourceValues(forKeys: Self.resourceKeys) else { continue }
            let isDirectory = values.isDirectory ?? false
            guard matches(name: url.lastPathComponent, isDirectory: isDirectory, size: Int64(values.fileSize ?? 0),
                          modified: values.contentModificationDate ?? .distantPast, tags: values.tagNames ?? []) else { continue }
            if items.count == Self.resultLimit { return (items, true) }
            let parent = url.deletingLastPathComponent().resolvingSymlinksInPath().path + "/"
            let relative = parent.hasPrefix(prefix) && parent != prefix ? String(parent.dropFirst(prefix.count)) : nil
            if let item = FileItem(contentsOf: url, relativePath: relative) { items.append(item) }
        }
        return (items, false)
    }
}

/// The user's smart folders, persisted as JSON in Application Support.
@Observable
final class SmartFolderStore {
    private(set) var folders: [SmartFolder] = []
    @ObservationIgnored private let fileURL: URL?

    static var defaultFileURL: URL? {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first?
            .appendingPathComponent("Win Finder/SmartFolders.json")
    }

    init(fileURL: URL? = SmartFolderStore.defaultFileURL) {
        self.fileURL = fileURL
        guard let fileURL, let data = try? Data(contentsOf: fileURL) else { return }
        do {
            folders = try JSONDecoder().decode([SmartFolder].self, from: data)
        } catch {
            // Leave the unreadable file in place; it is replaced only when the user saves again.
            Log.persistence.error("Smart folders file is unreadable: \(error.localizedDescription)")
        }
    }

    /// Adds a new smart folder or replaces the one with the same identifier.
    func save(_ folder: SmartFolder) throws {
        var updated = folders
        if let index = updated.firstIndex(where: { $0.id == folder.id }) { updated[index] = folder } else { updated.append(folder) }
        try persist(updated)
    }

    func remove(_ folder: SmartFolder) throws {
        try persist(folders.filter { $0.id != folder.id })
    }

    private func persist(_ updated: [SmartFolder]) throws {
        if let fileURL {
            try FileManager.default.createDirectory(at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            try encoder.encode(updated).write(to: fileURL, options: .atomic)
        }
        folders = updated
    }
}
