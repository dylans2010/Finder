import OSLog
import Foundation

/// What a file operation did, in enough detail to reverse it. Steps are listed in
/// the order they happened; undo reverses them back to front.
nonisolated struct FileOperationRecord: Identifiable, Sendable, Equatable {
    enum Step: Sendable, Equatable {
        /// An item moved or was renamed.
        case relocate(from: URL, to: URL)
        /// An item was created (new file, folder or copy). `trashedAt` is set while undone.
        case created(URL, trashedAt: URL?)
        /// An item was moved to the Trash.
        case trashed(original: URL, trashedAt: URL)
    }

    var id = UUID()
    let kind: FileOperationKind
    var steps: [Step]

    /// e.g. "Rename “a.txt”" or "Move 3 Items", for the Undo menu item.
    var actionName: String {
        let names = steps.compactMap { step -> String? in
            switch step {
            case .relocate(let from, _): from.lastPathComponent
            case .created(let url, _): url.lastPathComponent
            case .trashed: nil
            }
        }
        // A replace-on-transfer also trashes items; those are not what the user named.
        let primary = names.isEmpty ? steps.compactMap { step -> String? in
            if case .trashed(let original, _) = step { return original.lastPathComponent }
            return nil
        } : names
        return kind.actionName(count: primary.count, firstName: primary.first)
    }

    /// The paths shown in the history window.
    var paths: [String] {
        steps.map { step in
            switch step {
            case .relocate(let from, let to): "\(from.path) → \(to.path)"
            case .created(let url, _): url.path
            case .trashed(let original, _): original.path
            }
        }
    }
}

nonisolated enum FileOperationKind: String, Codable, Sendable, CaseIterable {
    case rename, move, copy, create, trash, deletePermanently, organize, sync, undo, redo

    var title: String {
        switch self {
        case .rename: String(localized: "Rename")
        case .move: String(localized: "Move")
        case .copy: String(localized: "Copy")
        case .create: String(localized: "New Item")
        case .trash: String(localized: "Move to Trash")
        case .deletePermanently: String(localized: "Delete Immediately")
        case .organize: String(localized: "Organize")
        case .sync: String(localized: "Sync Folder")
        case .undo: String(localized: "Undo")
        case .redo: String(localized: "Redo")
        }
    }

    var symbol: String {
        switch self {
        case .rename: "pencil"
        case .move: "arrow.right.doc.on.clipboard"
        case .copy: "doc.on.doc"
        case .create: "plus"
        case .trash: "trash"
        case .deletePermanently: "xmark.bin"
        case .organize: "tray.2"
        case .sync: "arrow.triangle.2.circlepath"
        case .undo: "arrow.uturn.backward"
        case .redo: "arrow.uturn.forward"
        }
    }

    func actionName(count: Int, firstName: String?) -> String {
        if count == 0 { return title }
        if count == 1, let firstName {
            return String(format: String(localized: "%@ “%@”"), title, firstName)
        }
        return String(format: String(localized: "%@ %lld Items"), title, Int64(count))
    }
}

/// Reverses and replays recorded operations. The filesystem is checked first:
/// if any item is no longer where the record expects it, or a destination is
/// taken, nothing is changed and the problem is reported. Nothing is overwritten.
nonisolated enum OperationReversal {
    enum Direction: Sendable { case undo, redo }

    struct Outcome: Sendable {
        /// The record in its new state, or nil if it could not be applied.
        var record: FileOperationRecord?
        var errors: [String] = []
    }

    private enum Action {
        case move(from: URL, to: URL)
        case trash(URL)
    }

    @concurrent
    static func perform(_ record: FileOperationRecord, _ direction: Direction, trash: FileTrash) async -> Outcome {
        apply(record, direction, trash: trash)
    }

    static func apply(_ record: FileOperationRecord, _ direction: Direction, trash: FileTrash) -> Outcome {
        let order = direction == .undo ? Array(record.steps.indices.reversed()) : Array(record.steps.indices)
        var plan: [(index: Int, action: Action)] = []
        for index in order {
            switch (record.steps[index], direction) {
            case (.relocate(let from, let to), .undo): plan.append((index, .move(from: to, to: from)))
            case (.relocate(let from, let to), .redo): plan.append((index, .move(from: from, to: to)))
            case (.created(let url, nil), .undo): plan.append((index, .trash(url)))
            case (.created(let url, let trashed?), .redo): plan.append((index, .move(from: trashed, to: url)))
            case (.trashed(let original, let trashed), .undo): plan.append((index, .move(from: trashed, to: original)))
            case (.trashed(let original, _), .redo): plan.append((index, .trash(original)))
            case (.created, _):
                return Outcome(record: nil, errors: [String(localized: "The operation is in an unexpected state and can’t be reversed.")])
            }
        }
        let groups = group(plan)
        if let problem = validate(groups) { return Outcome(record: nil, errors: [problem]) }

        var updated = record
        for group in groups {
            switch group {
            case .moves(let moves):
                if let error = performMoves(moves.map(\.1)) { return Outcome(record: nil, errors: [error]) }
            case .trash(let index, let url):
                do {
                    let trashed = try trash.moveToTrash(url)
                    switch updated.steps[index] {
                    case .created(let created, _): updated.steps[index] = .created(created, trashedAt: trashed)
                    case .trashed(let original, _): updated.steps[index] = .trashed(original: original, trashedAt: trashed)
                    case .relocate: break
                    }
                } catch {
                    return Outcome(record: nil, errors: ["\(url.path): \(error.localizedDescription)"])
                }
            }
        }
        if direction == .redo {
            for index in updated.steps.indices {
                if case .created(let url, _) = updated.steps[index] { updated.steps[index] = .created(url, trashedAt: nil) }
            }
        }
        return Outcome(record: updated)
    }

    // MARK: Planning

    private enum Group {
        case moves([(Int, (from: URL, to: URL))])
        case trash(Int, URL)
    }

    /// Consecutive moves form one group, applied as if simultaneous, so a batch
    /// that swapped names can be reversed.
    private static func group(_ plan: [(index: Int, action: Action)]) -> [Group] {
        var groups: [Group] = []
        for (index, action) in plan {
            switch action {
            case .move(let from, let to):
                if case .moves(var moves) = groups.last {
                    moves.append((index, (from, to)))
                    groups[groups.count - 1] = .moves(moves)
                } else {
                    groups.append(.moves([(index, (from, to))]))
                }
            case .trash(let url):
                groups.append(.trash(index, url))
            }
        }
        return groups
    }

    // Default macOS volumes are case-insensitive; on a case-sensitive one this is
    // only stricter, and the non-overwriting move still refuses a real clash.
    private static func key(_ url: URL) -> String { url.standardizedFileURL.path.lowercased() }

    static func itemExists(_ url: URL) -> Bool {
        FileManager.default.fileExists(atPath: url.path)
            || (try? url.resourceValues(forKeys: [.isSymbolicLinkKey]).isSymbolicLink) == true
    }

    /// Simulates the plan against the current filesystem. Returns the first problem.
    private static func validate(_ groups: [Group]) -> String? {
        var vacated = Set<String>()
        var occupied = Set<String>()
        func exists(_ url: URL) -> Bool {
            let path = key(url)
            if occupied.contains(path) { return true }
            if vacated.contains(path) { return false }
            return itemExists(url)
        }
        func missing(_ url: URL) -> String {
            String(format: String(localized: "“%@” is no longer where it was, so nothing was changed."), url.path)
        }
        for group in groups {
            switch group {
            case .moves(let moves):
                for (_, move) in moves where !exists(move.from) { return missing(move.from) }
                for (_, move) in moves {
                    vacated.insert(key(move.from))
                    occupied.remove(key(move.from))
                }
                for (_, move) in moves {
                    if exists(move.to) {
                        return String(format: String(localized: "An item named “%@” is in the way, so nothing was changed."), move.to.path)
                    }
                    if !exists(move.to.deletingLastPathComponent()) { return missing(move.to.deletingLastPathComponent()) }
                    occupied.insert(key(move.to))
                    vacated.remove(key(move.to))
                }
            case .trash(_, let url):
                guard exists(url) else { return missing(url) }
                vacated.insert(key(url))
                occupied.remove(key(url))
            }
        }
        return nil
    }

    // MARK: Execution

    /// Moves directly, or through temporary names when one destination is
    /// another item's current name.
    private static func performMoves(_ moves: [(from: URL, to: URL)]) -> String? {
        let fm = FileManager()
        let sources = Set(moves.map { key($0.from) })
        guard moves.contains(where: { sources.contains(key($0.to)) }) else {
            for move in moves {
                do { try fm.moveItem(at: move.from, to: move.to) }
                catch { return "\(move.from.path): \(error.localizedDescription)" }
            }
            return nil
        }
        var staged: [(temporary: URL, move: (from: URL, to: URL))] = []
        for move in moves {
            let temporary = move.from.deletingLastPathComponent().appendingPathComponent(".winfinder-undo-" + UUID().uuidString)
            do {
                try fm.moveItem(at: move.from, to: temporary)
                staged.append((temporary, move))
            } catch {
                restore(staged, using: fm)
                return "\(move.from.path): \(error.localizedDescription)"
            }
        }
        var failure: String?
        for (temporary, move) in staged {
            do { try fm.moveItem(at: temporary, to: move.to) }
            catch {
                failure = failure ?? "\(move.from.path): \(error.localizedDescription)"
                // Rather the original name than a hidden temporary one.
                do { try fm.moveItem(at: temporary, to: move.from) }
                catch { Log.fileOperations.error("Could not restore \(temporary.path, privacy: .private): \(error.localizedDescription)") }
            }
        }
        return failure
    }

    private static func restore(_ staged: [(temporary: URL, move: (from: URL, to: URL))], using fm: FileManager) {
        for (temporary, move) in staged {
            do { try fm.moveItem(at: temporary, to: move.from) }
            catch { Log.fileOperations.error("Could not restore \(temporary.path, privacy: .private): \(error.localizedDescription)") }
        }
    }
}
