import Foundation

/// Compares the files of two folders by relative path and content. Read-only.
nonisolated enum FolderComparison {
    struct Result: Sendable, Equatable {
        var onlyInFirst: [String] = []
        var onlyInSecond: [String] = []
        var different: [String] = []
        var identicalCount = 0
    }

    /// Returns nil if cancelled. Files match when their bytes match; sizes are
    /// compared first so contents are hashed only when they could be equal.
    @concurrent
    static func compare(_ first: URL, _ second: URL) async -> Result? {
        guard let firstFiles = files(in: first), let secondFiles = files(in: second) else { return nil }
        var result = Result()
        for (path, size) in firstFiles.sorted(by: { $0.key < $1.key }) {
            if Task.isCancelled { return nil }
            guard let otherSize = secondFiles[path] else {
                result.onlyInFirst.append(path)
                continue
            }
            let same = size == otherSize
                && (try? FileChecksum.sha256(of: first.appendingPathComponent(path)))
                    == (try? FileChecksum.sha256(of: second.appendingPathComponent(path)))
            if same { result.identicalCount += 1 } else { result.different.append(path) }
        }
        result.onlyInSecond = secondFiles.keys.filter { firstFiles[$0] == nil }.sorted()
        return result
    }

    /// Relative path → size for every regular, non-hidden file under `root`.
    private static func files(in root: URL) -> [String: Int64]? {
        let keys: [URLResourceKey] = [.isRegularFileKey, .fileSizeKey]
        guard let enumerator = FileManager.default.enumerator(
            at: root, includingPropertiesForKeys: keys, options: [.skipsHiddenFiles], errorHandler: { _, _ in true }
        ) else { return [:] }
        let prefix = root.resolvingSymlinksInPath().path + "/"
        var files: [String: Int64] = [:]
        while let url = enumerator.nextObject() as? URL {
            if Task.isCancelled { return nil }
            guard let values = try? url.resourceValues(forKeys: Set(keys)), values.isRegularFile == true else { continue }
            let path = url.resolvingSymlinksInPath().path
            guard path.hasPrefix(prefix) else { continue }
            files[String(path.dropFirst(prefix.count))] = Int64(values.fileSize ?? 0)
        }
        return files
    }
}
