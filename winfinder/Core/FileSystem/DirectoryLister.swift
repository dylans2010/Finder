import Foundation

/// Blocking directory reads. The async entry points run off the caller's actor.
nonisolated enum DirectoryLister {
    @concurrent
    static func contents(of directory: URL, includingHidden: Bool = false) async throws -> [FileItem] {
        let urls = try FileManager.default.contentsOfDirectory(
            at: directory,
            includingPropertiesForKeys: Array(FileItem.resourceKeys),
            options: includingHidden ? [] : [.skipsHiddenFiles]
        )
        return urls.compactMap { FileItem(contentsOf: $0) }
    }

    static func isDirectory(atPath path: String) -> Bool {
        var isDirectory: ObjCBool = false
        return FileManager.default.fileExists(atPath: path, isDirectory: &isDirectory) && isDirectory.boolValue
    }

    /// Names of the visible subfolders, in Finder order.
    static func subdirectoryNames(of directory: URL, includingHidden: Bool = false) throws -> [String] {
        try FileManager.default.contentsOfDirectory(
            at: directory,
            includingPropertiesForKeys: [.isDirectoryKey],
            options: includingHidden ? [] : [.skipsHiddenFiles]
        )
        .filter { (try? $0.resourceValues(forKeys: [.isDirectoryKey]))?.isDirectory == true }
        .map(\.lastPathComponent)
        .sorted { $0.localizedStandardCompare($1) == .orderedAscending }
    }

    /// The closest ancestor that still exists, for when a folder disappears
    /// (deleted externally, volume ejected, network share dropped).
    static func nearestExistingDirectory(from path: String) -> String {
        var url = URL(fileURLWithPath: path)
        while url.path != "/", !isDirectory(atPath: url.path) {
            url.deleteLastPathComponent()
        }
        return url.path
    }
}
