import Foundation

nonisolated enum NameCollision {
    /// A URL in `directory` that does not collide with an existing item, formed by
    /// appending " 1", " 2", … before the extension. Callers must still use
    /// non-overwriting operations: another process can claim the name meanwhile.
    static func availableURL(forName name: String, in directory: URL, firstSuffix: Int = 1) -> URL {
        let fileName = name as NSString
        let ext = fileName.pathExtension
        let stem = ext.isEmpty ? name : fileName.deletingPathExtension
        var candidate = directory.appendingPathComponent(name)
        var suffix = firstSuffix
        while exists(candidate) {
            candidate = directory.appendingPathComponent(ext.isEmpty ? "\(stem) \(suffix)" : "\(stem) \(suffix).\(ext)")
            suffix += 1
        }
        return candidate
    }

    // resourceValues also detects dangling symlinks, unlike fileExists.
    private static func exists(_ url: URL) -> Bool {
        FileManager.default.fileExists(atPath: url.path)
            || (try? url.resourceValues(forKeys: [.isSymbolicLinkKey]).isSymbolicLink) == true
    }
}
