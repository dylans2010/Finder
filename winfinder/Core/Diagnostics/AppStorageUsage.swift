import Foundation

/// What Win Finder keeps in its Application Support folder, measured off the main actor.
nonisolated struct AppStorageUsage: Sendable, Equatable {
    struct Entry: Sendable, Equatable, Identifiable {
        let name: String
        let isDirectory: Bool
        /// Bytes; for a folder, the total of the files inside it.
        let size: Int64
        var id: String { name }
    }

    var entries: [Entry] = []
    var totalSize: Int64 { entries.reduce(0) { $0 + $1.size } }

    static var defaultDirectory: URL? {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first?
            .appendingPathComponent("Win Finder", isDirectory: true)
    }

    /// Top-level items of `directory` with their sizes. A missing folder is empty.
    @concurrent
    static func measure(_ directory: URL) async -> AppStorageUsage {
        let fileManager = FileManager.default
        guard let children = try? fileManager.contentsOfDirectory(
            at: directory, includingPropertiesForKeys: [.isDirectoryKey, .fileSizeKey]
        ) else { return AppStorageUsage() }
        var usage = AppStorageUsage()
        for child in children {
            if Task.isCancelled { break }
            let isDirectory = (try? child.resourceValues(forKeys: [.isDirectoryKey]))?.isDirectory == true
            let size = isDirectory ? folderSize(child) : fileSize(child)
            usage.entries.append(Entry(name: child.lastPathComponent, isDirectory: isDirectory, size: size))
        }
        usage.entries.sort { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        return usage
    }

    private static func fileSize(_ url: URL) -> Int64 {
        Int64((try? url.resourceValues(forKeys: [.fileSizeKey]))?.fileSize ?? 0)
    }

    private static func folderSize(_ url: URL) -> Int64 {
        guard let enumerator = FileManager.default.enumerator(
            at: url, includingPropertiesForKeys: [.fileSizeKey, .isRegularFileKey], errorHandler: { _, _ in true }
        ) else { return 0 }
        var total: Int64 = 0
        while let file = enumerator.nextObject() as? URL {
            if Task.isCancelled { break }
            let values = try? file.resourceValues(forKeys: [.fileSizeKey, .isRegularFileKey])
            if values?.isRegularFile == true { total += Int64(values?.fileSize ?? 0) }
        }
        return total
    }
}
