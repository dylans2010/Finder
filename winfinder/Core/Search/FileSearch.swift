import Foundation

/// A compiled search query.
///
/// - `.pdf` matches files with that extension; `.` matches any file with an extension.
/// - `doc*`, `*.pdf`, `?eport` use `*` and `?` wildcards against the whole name.
/// - Anything else is a case-insensitive substring match.
nonisolated struct SearchPattern {
    private enum Kind {
        case anyExtension
        case fileExtension(String)
        case wildcard(NSPredicate)
        case substring(String)
    }

    private let kind: Kind

    init?(_ query: String) {
        let pattern = query.trimmingCharacters(in: .whitespaces)
        guard !pattern.isEmpty else { return nil }
        let hasWildcard = pattern.contains("*") || pattern.contains("?")
        if pattern.hasPrefix("."), !hasWildcard {
            let ext = pattern.dropFirst().lowercased()
            kind = ext.isEmpty ? .anyExtension : .fileExtension(ext)
        } else if hasWildcard {
            kind = .wildcard(NSPredicate(format: "SELF LIKE[c] %@", pattern))
        } else {
            kind = .substring(pattern)
        }
    }

    func matches(_ name: String) -> Bool {
        switch kind {
        case .anyExtension:
            return !(name as NSString).pathExtension.isEmpty
        case .fileExtension(let ext):
            return (name as NSString).pathExtension.lowercased() == ext
        case .wildcard(let predicate):
            return predicate.evaluate(with: name)
        case .substring(let text):
            return name.localizedCaseInsensitiveContains(text)
        }
    }
}

nonisolated enum FileSearch {
    /// The default cap on results; callers may pass another `limit`.
    static let resultLimit = 500

    struct Outcome: Sendable {
        var items: [FileItem] = []
        var isTruncated = false
    }

    /// Recursively searches `base`, off the caller's actor. Returns nil when the
    /// surrounding task is cancelled, so stale results are never published.
    @concurrent
    static func run(query: String, in base: URL, includingHidden: Bool = false,
                    limit: Int = resultLimit, includingPackageContents: Bool = true) async -> Outcome? {
        guard let pattern = SearchPattern(query) else { return Outcome() }
        guard let enumerator = FileManager.default.enumerator(
            at: base,
            includingPropertiesForKeys: Array(FileItem.resourceKeys),
            options: options(includingHidden: includingHidden, includingPackageContents: includingPackageContents),
            errorHandler: { _, _ in true }   // unreadable subfolders are skipped, not fatal
        ) else { return Outcome() }

        // The enumerator may report resolved paths (/private/var for /var), so compare resolved forms.
        let resolvedBase = base.resolvingSymlinksInPath().path
        let basePrefix = resolvedBase == "/" ? "/" : resolvedBase + "/"
        var outcome = Outcome()
        while let url = enumerator.nextObject() as? URL {
            if Task.isCancelled { return nil }
            guard pattern.matches(url.lastPathComponent) else { continue }
            if outcome.items.count >= limit {
                outcome.isTruncated = true
                break
            }
            let parent = url.deletingLastPathComponent().resolvingSymlinksInPath().path + "/"
            let relativePath = parent.hasPrefix(basePrefix) && parent != basePrefix
                ? String(parent.dropFirst(basePrefix.count)) : nil
            if let item = FileItem(contentsOf: url, relativePath: relativePath) {
                outcome.items.append(item)
            }
        }
        return Task.isCancelled ? nil : outcome
    }

    private static func options(includingHidden: Bool, includingPackageContents: Bool) -> FileManager.DirectoryEnumerationOptions {
        var options: FileManager.DirectoryEnumerationOptions = []
        if !includingHidden { options.insert(.skipsHiddenFiles) }
        if !includingPackageContents { options.insert(.skipsPackageDescendants) }
        return options
    }
}
