import Foundation

/// What to do with a transferred item whose name is already taken in the destination.
nonisolated enum ConflictPolicy: String, Sendable, CaseIterable, Identifiable {
    /// Transfer under a numbered name ("name 1.ext"). The default.
    case keepBoth
    /// Move the existing item to the Trash, then transfer under its name.
    case replace
    /// Leave the existing item and don't transfer this one.
    case skip

    var id: String { rawValue }

    var title: String {
        switch self {
        case .keepBoth: String(localized: "Keep Both")
        case .replace: String(localized: "Replace")
        case .skip: String(localized: "Skip")
        }
    }
}

/// A source whose name already exists in the transfer's destination.
nonisolated struct TransferConflict: Identifiable, Sendable, Equatable {
    let source: URL
    let existing: URL
    let sourceSize: Int64?
    let sourceDate: Date?
    let existingSize: Int64?
    let existingDate: Date?
    let existingIsDirectory: Bool
    var id: URL { source }
}

nonisolated enum TransferConflicts {
    /// The sources that would collide with an existing item in `destination`.
    /// Moves within the same folder and copies of an item next to itself
    /// (Duplicate) are not conflicts: they always keep both.
    @concurrent
    static func find(_ sources: [URL], destination: URL, moving: Set<URL>) async -> [TransferConflict] {
        let resolvedDestination = destination.resolvingSymlinksInPath().standardizedFileURL
        let keys: Set<URLResourceKey> = [.fileSizeKey, .contentModificationDateKey, .isDirectoryKey]
        var conflicts: [TransferConflict] = []
        for source in sources {
            if Task.isCancelled { return [] }
            let parent = source.deletingLastPathComponent().resolvingSymlinksInPath().standardizedFileURL
            guard parent != resolvedDestination else { continue }
            let existing = destination.appendingPathComponent(source.lastPathComponent)
            guard OperationReversal.itemExists(existing) else { continue }
            let sourceValues = try? source.resourceValues(forKeys: keys)
            let existingValues = try? existing.resourceValues(forKeys: keys)
            conflicts.append(TransferConflict(
                source: source, existing: existing,
                sourceSize: sourceValues?.fileSize.map(Int64.init), sourceDate: sourceValues?.contentModificationDate,
                existingSize: existingValues?.fileSize.map(Int64.init), existingDate: existingValues?.contentModificationDate,
                existingIsDirectory: existingValues?.isDirectory ?? false))
        }
        return conflicts
    }
}
