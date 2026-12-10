import AppKit

/// A transfer waiting for the user to decide what happens to names that are
/// already taken in its destination. Answered exactly once.
@Observable
final class TransferConflictRequest: Identifiable {
    let conflicts: [TransferConflict]
    @ObservationIgnored private var continuation: CheckedContinuation<[URL: ConflictPolicy]?, Never>?

    init(conflicts: [TransferConflict], continuation: CheckedContinuation<[URL: ConflictPolicy]?, Never>) {
        self.conflicts = conflicts
        self.continuation = continuation
    }

    var isAnswered: Bool { continuation == nil }

    /// nil cancels the transfer.
    func answer(_ policies: [URL: ConflictPolicy]?) {
        continuation?.resume(returning: policies)
        continuation = nil
    }
}

extension BrowserSession {
    // MARK: Conflicts

    /// Shows the conflict sheet and waits for the answer. Cancelling the transfer
    /// dismisses the sheet.
    func resolveConflicts(_ conflicts: [TransferConflict]) async -> [URL: ConflictPolicy]? {
        await withTaskCancellationHandler {
            await withCheckedContinuation { continuation in
                transferConflictRequest = TransferConflictRequest(conflicts: conflicts, continuation: continuation)
            }
        } onCancel: { [weak self] in
            Task { @MainActor [weak self] in
                guard let self, let pending = self.transferConflictRequest, pending.conflicts == conflicts else { return }
                self.finishConflicts(pending, with: nil)
            }
        }
    }

    func finishConflicts(_ request: TransferConflictRequest, with policies: [URL: ConflictPolicy]?) {
        request.answer(policies)
        if transferConflictRequest === request { transferConflictRequest = nil }
    }

    // MARK: Undo and redo

    var canUndoFileOperation: Bool { model.operations?.canUndo ?? false }
    var canRedoFileOperation: Bool { model.operations?.canRedo ?? false }

    func undoFileOperation() {
        guard let operations = model.operations else { return }
        let trash = model.trash
        Task {
            let errors = await operations.undo(trash: trash)
            errors.forEach(model.report)
            model.reload()
        }
    }

    func redoFileOperation() {
        guard let operations = model.operations else { return }
        let trash = model.trash
        Task {
            let errors = await operations.redo(trash: trash)
            errors.forEach(model.report)
            model.reload()
        }
    }
}
