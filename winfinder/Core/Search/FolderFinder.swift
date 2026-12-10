import Foundation

/// Recursive "find" scans for the Find in Folder sheet. Read-only: it lists
/// matches and never changes anything.
nonisolated enum FolderFinder {
    enum Criterion: Equatable, Sendable {
        case largeFiles(minimumSize: Int64)
        case recentlyModified(days: Int)
        case emptyFolders
        case duplicates
        case oldFiles(days: Int)
    }

    struct Match: Identifiable, Equatable, Sendable {
        let url: URL
        let size: Int64
        let modified: Date
        let isDirectory: Bool
        /// Duplicate files share a group number; nil for other criteria.
        var group: Int?
        var id: URL { url }

        var item: FileItem {
            FileItem(url: url, name: url.lastPathComponent, modificationDate: modified, size: size, isDirectory: isDirectory)
        }
    }

    struct Outcome: Equatable, Sendable {
        var matches: [Match]
        var isTruncated: Bool
    }

    static let resultLimit = 5000

    /// Walks `folder` off the caller's actor, skipping hidden items and package
    /// contents. `progress` receives the number of items examined so far, in
    /// batches. Returns nil if cancelled.
    @concurrent
    static func scan(_ folder: URL, for criterion: Criterion, now: Date = Date(),
                     progress: @escaping @Sendable (Int) -> Void = { _ in }) async -> Outcome? {
        let keys: [URLResourceKey] = [.isDirectoryKey, .isRegularFileKey, .isPackageKey, .fileSizeKey, .contentModificationDateKey]
        guard let enumerator = FileManager.default.enumerator(
            at: folder, includingPropertiesForKeys: keys, options: [.skipsHiddenFiles, .skipsPackageDescendants],
            errorHandler: { _, _ in true }
        ) else { return Outcome(matches: [], isTruncated: false) }

        var matches: [Match] = []
        var filesBySize: [Int64: [URL]] = [:]
        var details: [URL: Date] = [:]
        var examined = 0
        while let url = enumerator.nextObject() as? URL {
            if Task.isCancelled { return nil }
            examined += 1
            if examined % 250 == 0 { progress(examined) }
            guard let values = try? url.resourceValues(forKeys: Set(keys)) else { continue }
            let modified = values.contentModificationDate ?? .distantPast
            let isFolder = values.isDirectory == true && values.isPackage != true
            if isFolder {
                if criterion == .emptyFolders, isEmptyFolder(url) {
                    matches.append(Match(url: url, size: 0, modified: modified, isDirectory: true))
                }
                continue
            }
            guard values.isRegularFile == true || values.isPackage == true else { continue }
            let size = Int64(values.fileSize ?? 0)
            let age = now.timeIntervalSince(modified)
            switch criterion {
            case .largeFiles(let minimum):
                if values.isRegularFile == true, size >= minimum {
                    matches.append(Match(url: url, size: size, modified: modified, isDirectory: false))
                }
            case .recentlyModified(let days):
                if age <= Double(days) * 86400 {
                    matches.append(Match(url: url, size: size, modified: modified, isDirectory: false))
                }
            case .oldFiles(let days):
                if age > Double(days) * 86400 {
                    matches.append(Match(url: url, size: size, modified: modified, isDirectory: false))
                }
            case .duplicates:
                if values.isRegularFile == true, size > 0 {
                    filesBySize[size, default: []].append(url)
                    details[url] = modified
                }
            case .emptyFolders:
                break
            }
            if matches.count > resultLimit { break }
        }
        progress(examined)

        if criterion == .duplicates {
            let base = examined
            guard let groups = FolderAnalysis.duplicateGroups(filesBySize, onHashed: { count in
                if count % 20 == 0 { progress(base + count) }
            }) else { return nil }
            // Largest groups first: they recover the most space.
            let ordered = groups.sorted { ($0.size * Int64($0.urls.count), $0.urls[0].path) > ($1.size * Int64($1.urls.count), $1.urls[0].path) }
            for (index, group) in ordered.enumerated() {
                for url in group.urls {
                    matches.append(Match(url: url, size: group.size, modified: details[url] ?? .distantPast,
                                         isDirectory: false, group: index + 1))
                }
            }
        } else {
            switch criterion {
            case .largeFiles: matches.sort { ($0.size, $1.url.path) > ($1.size, $0.url.path) }
            case .recentlyModified: matches.sort { $0.modified > $1.modified }
            case .oldFiles: matches.sort { $0.modified < $1.modified }
            default: matches.sort { $0.url.path.localizedStandardCompare($1.url.path) == .orderedAscending }
            }
        }
        let isTruncated = matches.count > resultLimit
        return Outcome(matches: Array(matches.prefix(resultLimit)), isTruncated: isTruncated)
    }

    /// The same rule as Clean Folder: nothing in it except possibly .DS_Store.
    static func isEmptyFolder(_ url: URL) -> Bool {
        guard let contents = try? FileManager.default.contentsOfDirectory(atPath: url.path) else { return false }
        return contents.allSatisfy { $0 == ".DS_Store" }
    }
}
