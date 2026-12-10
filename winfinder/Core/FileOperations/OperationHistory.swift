import Foundation
import Observation
import OSLog

/// One line of the operation log shown in the File Operation History window.
nonisolated struct OperationLogEntry: Codable, Identifiable, Sendable, Equatable {
    var id = UUID()
    var date: Date
    var kind: FileOperationKind
    var title: String
    var paths: [String]
    var errors: [String]

    var succeeded: Bool { errors.isEmpty }
}

/// The app's file operations: an undo/redo stack of reversible operations, and
/// a bounded log of everything done, persisted as JSON in Application Support.
/// Shared by all windows, so Undo reverses the most recent operation anywhere.
@Observable
final class OperationHistory {
    nonisolated static let entryLimit = 500
    static let undoLimit = 100
    /// Paths kept per log entry; the rest are summarized.
    static let pathLimit = 50

    /// Oldest first.
    private(set) var entries: [OperationLogEntry] = []
    private(set) var undoStack: [FileOperationRecord] = []
    private(set) var redoStack: [FileOperationRecord] = []
    /// True while an undo or redo is running.
    private(set) var isBusy = false

    var canUndo: Bool { !isBusy && !undoStack.isEmpty }
    var canRedo: Bool { !isBusy && !redoStack.isEmpty }
    var undoActionName: String? { undoStack.last?.actionName }
    var redoActionName: String? { redoStack.last?.actionName }

    @ObservationIgnored private let fileURL: URL?
    @ObservationIgnored private var loadTask: Task<Void, Never>?
    // Writes are serialized so an older snapshot never replaces a newer one.
    private nonisolated static let writeQueue = DispatchQueue(label: "winfinder.operation-history", qos: .utility)

    nonisolated static var defaultFileURL: URL? {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first?
            .appendingPathComponent("Win Finder/OperationHistory.json")
    }

    /// Pass nil to keep the log in memory only.
    init(fileURL: URL?) {
        self.fileURL = fileURL
        guard let fileURL else { return }
        loadTask = Task { [weak self] in
            let loaded = await Self.load(from: fileURL)
            guard let self else { return }
            // Anything recorded while loading is newer than the file.
            self.entries = Array((loaded + self.entries).suffix(Self.entryLimit))
        }
    }

    /// Waits until the saved log has been read.
    func loaded() async {
        await loadTask?.value
    }

    // MARK: Recording

    /// Records a completed operation. If anything was done, it becomes the next
    /// thing Undo reverses and the redo stack is cleared.
    func record(_ record: FileOperationRecord, errors: [String] = []) {
        guard !record.steps.isEmpty || !errors.isEmpty else { return }
        if !record.steps.isEmpty {
            undoStack.append(record)
            if undoStack.count > Self.undoLimit { undoStack.removeFirst(undoStack.count - Self.undoLimit) }
            redoStack = []
        }
        log(record.kind, title: record.actionName, paths: record.paths, errors: errors)
    }

    /// Adds a log entry for an operation that cannot be undone.
    func log(_ kind: FileOperationKind, title: String, paths: [String], errors: [String] = []) {
        var shown = Array(paths.prefix(Self.pathLimit))
        if paths.count > Self.pathLimit {
            shown.append(String(format: String(localized: "and %lld more"), Int64(paths.count - Self.pathLimit)))
        }
        entries.append(OperationLogEntry(date: .now, kind: kind, title: title, paths: shown, errors: errors))
        if entries.count > Self.entryLimit { entries.removeFirst(entries.count - Self.entryLimit) }
        persist()
    }

    func clearLog() {
        entries = []
        persist()
    }

    // MARK: Undo and redo

    /// Reverses the most recent operation. Returns the problems, if any; a record
    /// that cannot be reversed is dropped so older ones stay reachable.
    @discardableResult
    func undo(trash: FileTrash = .system) async -> [String] {
        guard canUndo, let record = undoStack.popLast() else { return [] }
        return await reverse(record, .undo, trash: trash)
    }

    @discardableResult
    func redo(trash: FileTrash = .system) async -> [String] {
        guard canRedo, let record = redoStack.popLast() else { return [] }
        return await reverse(record, .redo, trash: trash)
    }

    private func reverse(_ record: FileOperationRecord, _ direction: OperationReversal.Direction, trash: FileTrash) async -> [String] {
        isBusy = true
        defer { isBusy = false }
        let outcome = await OperationReversal.perform(record, direction, trash: trash)
        if let updated = outcome.record {
            if direction == .undo { redoStack.append(updated) } else { undoStack.append(updated) }
        }
        let kind: FileOperationKind = direction == .undo ? .undo : .redo
        log(kind, title: kind.title + " " + record.actionName, paths: record.paths, errors: outcome.errors)
        return outcome.errors
    }

    // MARK: Persistence

    private func persist() {
        guard let fileURL else { return }
        let snapshot = entries
        Self.writeQueue.async {
            do {
                try FileManager.default.createDirectory(at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
                try JSONEncoder().encode(snapshot).write(to: fileURL, options: .atomic)
            } catch {
                Log.persistence.error("Could not save the operation history: \(error.localizedDescription)")
            }
        }
    }

    /// Waits until every write queued so far has finished.
    func waitForPendingWrites() async {
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            Self.writeQueue.async { continuation.resume() }
        }
    }

    /// Reads the saved log. An unreadable file is set aside (not deleted) and the
    /// log starts empty.
    @concurrent
    nonisolated static func load(from fileURL: URL) async -> [OperationLogEntry] {
        guard let data = try? Data(contentsOf: fileURL) else { return [] }
        do {
            return Array(try JSONDecoder().decode([OperationLogEntry].self, from: data).suffix(entryLimit))
        } catch {
            Log.persistence.error("Operation history is unreadable: \(error.localizedDescription)")
            let aside = fileURL.appendingPathExtension("corrupt")
            let fm = FileManager()
            try? fm.removeItem(at: aside)
            do { try fm.moveItem(at: fileURL, to: aside) }
            catch { Log.persistence.error("Could not set aside the unreadable history: \(error.localizedDescription)") }
            return []
        }
    }
}
