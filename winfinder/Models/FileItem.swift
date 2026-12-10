import Foundation

nonisolated struct FileItem: Identifiable, Sendable, Hashable {
    var id: URL { url }   // stable across reloads — same file = same id
    let url: URL
    let name: String
    let modificationDate: Date
    let size: Int64
    let isDirectory: Bool
    var relativePath: String? = nil   // set during recursive search; nil = direct child

    /// HFS-style presentation: a colon on disk is shown as a slash, as Finder does.
    var displayName: String { name.replacingOccurrences(of: ":", with: "/") }

    static func fileName(fromDisplayName displayName: String) -> String {
        displayName.replacingOccurrences(of: "/", with: ":")
    }
}

nonisolated extension FileItem {
    static let resourceKeys: Set<URLResourceKey> = [
        .contentModificationDateKey, .fileSizeKey, .isDirectoryKey,
    ]

    /// Reads metadata from disk; nil when the file vanished or is unreadable.
    init?(contentsOf url: URL, relativePath: String? = nil) {
        guard let values = try? url.resourceValues(forKeys: Self.resourceKeys) else { return nil }
        self.init(
            url: url,
            name: url.lastPathComponent,
            modificationDate: values.contentModificationDate ?? .distantPast,
            size: Int64(values.fileSize ?? 0),
            isDirectory: values.isDirectory ?? false,
            relativePath: relativePath
        )
    }
}
