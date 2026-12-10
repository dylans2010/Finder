import Foundation

/// Finds cleanup candidates in a folder using only deterministic checks. It
/// proposes; it never deletes. The user reviews and chooses what to trash.
nonisolated enum FolderAnalysis {
    enum Category: String, CaseIterable, Sendable {
        case duplicates, emptyFolders, largeFiles, oldInstallers, temporaryFiles

        var title: String {
            switch self {
            case .duplicates: String(localized: "Duplicate Files")
            case .emptyFolders: String(localized: "Empty Folders")
            case .largeFiles: String(localized: "Large Files")
            case .oldInstallers: String(localized: "Old Installers and Disk Images")
            case .temporaryFiles: String(localized: "Temporary and Partial Files")
            }
        }
    }

    struct Candidate: Identifiable, Sendable, Equatable {
        let url: URL
        let category: Category
        let size: Int64
        let reason: String
        var id: String { category.rawValue + ":" + url.path }
    }

    struct Options: Sendable {
        var largeFileThreshold: Int64 = 100 * 1024 * 1024
        var installerAge: TimeInterval = 30 * 24 * 3600
        var now = Date()
    }

    private static let installerExtensions: Set<String> = ["dmg", "pkg", "mpkg", "iso"]
    private static let temporaryExtensions: Set<String> = ["tmp", "temp", "part", "crdownload", "download"]

    /// Walks `folder` off the caller's actor. Returns nil if cancelled.
    @concurrent
    static func analyze(_ folder: URL, options: Options = Options()) async -> [Candidate]? {
        let keys: [URLResourceKey] = [.isDirectoryKey, .isRegularFileKey, .isPackageKey, .fileSizeKey, .contentModificationDateKey]
        guard let enumerator = FileManager.default.enumerator(
            at: folder, includingPropertiesForKeys: keys, options: [.skipsHiddenFiles, .skipsPackageDescendants],
            errorHandler: { _, _ in true }
        ) else { return [] }

        var candidates: [Candidate] = []
        var filesBySize: [Int64: [URL]] = [:]
        while let url = enumerator.nextObject() as? URL {
            if Task.isCancelled { return nil }
            guard let values = try? url.resourceValues(forKeys: Set(keys)) else { continue }
            if values.isDirectory == true {
                if values.isPackage != true,
                   let contents = try? FileManager.default.contentsOfDirectory(atPath: url.path),
                   contents.allSatisfy({ $0 == ".DS_Store" }) {
                    candidates.append(Candidate(url: url, category: .emptyFolders, size: 0,
                                                reason: String(localized: "Contains no items")))
                }
                continue
            }
            guard values.isRegularFile == true else { continue }
            let size = Int64(values.fileSize ?? 0)
            let ext = url.pathExtension.lowercased()
            if size > 0 { filesBySize[size, default: []].append(url) }
            if size >= options.largeFileThreshold {
                candidates.append(Candidate(url: url, category: .largeFiles, size: size,
                                            reason: ByteCountFormatter.string(fromByteCount: size, countStyle: .file)))
            }
            if installerExtensions.contains(ext), let modified = values.contentModificationDate,
               options.now.timeIntervalSince(modified) > options.installerAge {
                candidates.append(Candidate(url: url, category: .oldInstallers, size: size,
                                            reason: String(localized: "Installer not modified in over 30 days")))
            }
            if temporaryExtensions.contains(ext) || url.lastPathComponent.hasSuffix("~") {
                candidates.append(Candidate(url: url, category: .temporaryFiles, size: size,
                                            reason: String(localized: "Temporary or unfinished download")))
            }
        }

        guard let groups = duplicateGroups(filesBySize) else { return nil }
        for (size, sorted) in groups {
            // Keep the copy with the shortest path; propose the others.
            for url in sorted.dropFirst() {
                candidates.append(Candidate(
                    url: url, category: .duplicates, size: size,
                    reason: String(format: String(localized: "Identical to %@"), sorted[0].lastPathComponent)))
            }
        }
        return candidates.sorted { ($0.category.rawValue, $0.url.path) < ($1.category.rawValue, $1.url.path) }
    }

    /// Groups of identical files, each sorted shortest path first. Only files of
    /// equal size can be identical, so just those are hashed. Returns nil if cancelled.
    static func duplicateGroups(_ filesBySize: [Int64: [URL]],
                                onHashed: (Int) -> Void = { _ in }) -> [(size: Int64, urls: [URL])]? {
        var groups: [(size: Int64, urls: [URL])] = []
        var hashed = 0
        for (size, urls) in filesBySize where urls.count > 1 {
            var byHash: [String: [URL]] = [:]
            for url in urls {
                if Task.isCancelled { return nil }
                hashed += 1
                onHashed(hashed)
                guard let hash = try? FileChecksum.sha256(of: url) else { continue }
                byHash[hash, default: []].append(url)
            }
            for group in byHash.values where group.count > 1 {
                groups.append((size, group.sorted { ($0.path.count, $0.path) < ($1.path.count, $1.path) }))
            }
        }
        return groups
    }
}
