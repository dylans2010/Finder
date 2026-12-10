import Foundation
import Testing
@testable import Win_Finder

/// A Trash inside the test fixture, so tests never touch the user's Trash.
private func fixtureTrash(in root: URL) throws -> FileTrash {
    let folder = root.appendingPathComponent(".TestTrash")
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    return FileTrash { url in
        let destination = NameCollision.availableURL(forName: url.lastPathComponent, in: folder)
        try FileManager.default.moveItem(at: url, to: destination)
        return destination
    }
}

private func write(_ text: String, to url: URL) throws {
    try Data(text.utf8).write(to: url)
}

private func read(_ url: URL) throws -> String {
    try String(contentsOf: url, encoding: .utf8)
}

private func exists(_ url: URL) -> Bool { FileManager.default.fileExists(atPath: url.path) }

@MainActor
private func settle(_ done: () -> Bool) async throws {
    for _ in 0..<500 where !done() { try await Task.sleep(for: .milliseconds(20)) }
    #expect(done())
}

@Suite(.serialized) @MainActor
struct UndoRedoTests {
    private func makeModel(_ root: URL) throws -> (FileExplorerModel, OperationHistory) {
        let history = OperationHistory(fileURL: nil)
        let model = FileExplorerModel(startPath: root.path, operations: history, trash: try fixtureTrash(in: root))
        return (model, history)
    }

    @Test func renameUndoAndRedo() async throws {
        let root = try makeFixture()
        defer { try? FileManager.default.removeItem(at: root) }
        let original = root.appendingPathComponent("a.txt")
        try write("one", to: original)
        let (model, history) = try makeModel(root)
        await model.refresh()
        model.rename(try #require(model.items.first), to: "b.txt")
        #expect(history.undoActionName == "Rename “a.txt”")
        #expect(await history.undo(trash: model.trash).isEmpty)
        #expect(try read(original) == "one")
        #expect(!exists(root.appendingPathComponent("b.txt")))
        #expect(history.canRedo && !history.canUndo)
        #expect(await history.redo(trash: model.trash).isEmpty)
        #expect(try read(root.appendingPathComponent("b.txt")) == "one")
        #expect(history.canUndo && !history.canRedo)
    }

    @Test func undoRefusesToOverwriteAndReports() async throws {
        let root = try makeFixture()
        defer { try? FileManager.default.removeItem(at: root) }
        try write("one", to: root.appendingPathComponent("a.txt"))
        let (model, history) = try makeModel(root)
        await model.refresh()
        model.rename(try #require(model.items.first), to: "b.txt")
        try write("newcomer", to: root.appendingPathComponent("a.txt"))
        let errors = await history.undo(trash: model.trash)
        #expect(errors.count == 1)
        #expect(try read(root.appendingPathComponent("a.txt")) == "newcomer")
        #expect(try read(root.appendingPathComponent("b.txt")) == "one")
        // The record that failed is dropped rather than left blocking older ones.
        #expect(!history.canUndo && !history.canRedo)
        #expect(history.entries.last?.kind == .undo)
        #expect(history.entries.last?.succeeded == false)
    }

    @Test func undoRefusesWhenItemIsGone() async throws {
        let root = try makeFixture()
        defer { try? FileManager.default.removeItem(at: root) }
        try write("one", to: root.appendingPathComponent("a.txt"))
        let (model, history) = try makeModel(root)
        await model.refresh()
        model.rename(try #require(model.items.first), to: "b.txt")
        try FileManager.default.removeItem(at: root.appendingPathComponent("b.txt"))
        #expect(await history.undo(trash: model.trash).count == 1)
        #expect(!exists(root.appendingPathComponent("a.txt")))
    }

    @Test func batchRenameThatSwapsNamesIsUndone() async throws {
        let root = try makeFixture()
        defer { try? FileManager.default.removeItem(at: root) }
        let a = root.appendingPathComponent("a.txt"), b = root.appendingPathComponent("b.txt")
        try write("A", to: a)
        try write("B", to: b)
        let (model, history) = try makeModel(root)
        await model.refresh()
        model.applyBatchRename([BatchRename.Change(url: a, newName: "b.txt"), BatchRename.Change(url: b, newName: "a.txt")])
        #expect(try read(a) == "B")
        #expect(history.undoActionName == "Rename 2 Items")
        #expect(await history.undo(trash: model.trash).isEmpty)
        #expect(try read(a) == "A")
        #expect(try read(b) == "B")
        #expect(await history.redo(trash: model.trash).isEmpty)
        #expect(try read(a) == "B")
        #expect(Set(try FileManager.default.contentsOfDirectory(atPath: root.path)) == ["a.txt", "b.txt", ".TestTrash"])
    }

    @Test func moveIsUndoneAndRedone() async throws {
        let root = try makeFixture()
        defer { try? FileManager.default.removeItem(at: root) }
        let destination = root.appendingPathComponent("dest")
        try FileManager.default.createDirectory(at: destination, withIntermediateDirectories: false)
        let source = root.appendingPathComponent("note.txt")
        try write("note", to: source)
        let (model, history) = try makeModel(root)
        await model.refresh()
        model.moveFiles([source], to: destination.path, copy: false)
        try await settle { !model.isTransferring }
        #expect(history.undoActionName == "Move “note.txt”")
        #expect(await history.undo(trash: model.trash).isEmpty)
        #expect(try read(source) == "note")
        #expect(!exists(destination.appendingPathComponent("note.txt")))
        #expect(await history.redo(trash: model.trash).isEmpty)
        #expect(try read(destination.appendingPathComponent("note.txt")) == "note")
        #expect(!exists(source))
    }

    @Test func organizeIsUndone() async throws {
        let root = try makeFixture()
        defer { try? FileManager.default.removeItem(at: root) }
        let file = root.appendingPathComponent("photo.png")
        try write("png", to: file)
        let (model, history) = try makeModel(root)
        await model.refresh()
        model.organize([FolderOrganizer.Move(source: file, folderName: "Images")])
        try await settle { history.canUndo }
        #expect(exists(root.appendingPathComponent("Images/photo.png")))
        #expect(await history.undo(trash: model.trash).isEmpty)
        #expect(try read(file) == "png")
    }

    @Test func createdFolderAndFileGoToTrashOnUndoAndReturnOnRedo() async throws {
        let root = try makeFixture()
        defer { try? FileManager.default.removeItem(at: root) }
        let (model, history) = try makeModel(root)
        await model.refresh()
        model.createFolder(named: "New")
        model.createFile(named: "x.txt", contents: Data("x".utf8))
        let folder = root.appendingPathComponent("New"), file = root.appendingPathComponent("x.txt")
        #expect(await history.undo(trash: model.trash).isEmpty)
        #expect(!exists(file))
        #expect(exists(root.appendingPathComponent(".TestTrash/x.txt")))
        #expect(await history.undo(trash: model.trash).isEmpty)
        #expect(!exists(folder))
        #expect(await history.redo(trash: model.trash).isEmpty)
        #expect(exists(folder))
        #expect(await history.redo(trash: model.trash).isEmpty)
        #expect(try read(file) == "x")
        // Undo again after redo: the step is back in its "done" state.
        #expect(await history.undo(trash: model.trash).isEmpty)
        #expect(!exists(file))
    }

    @Test func duplicateUndoTrashesTheCopyOnly() async throws {
        let root = try makeFixture()
        defer { try? FileManager.default.removeItem(at: root) }
        let original = root.appendingPathComponent("a.txt")
        try write("one", to: original)
        let (model, history) = try makeModel(root)
        await model.refresh()
        model.duplicate(model.items)
        try await settle { !model.isTransferring }
        #expect(exists(root.appendingPathComponent("a 1.txt")))
        #expect(await history.undo(trash: model.trash).isEmpty)
        #expect(!exists(root.appendingPathComponent("a 1.txt")))
        #expect(try read(original) == "one")
    }

    @Test func trashIsUndoneFromTheTrashLocation() async throws {
        let root = try makeFixture()
        defer { try? FileManager.default.removeItem(at: root) }
        let file = root.appendingPathComponent("a.txt")
        try write("one", to: file)
        let (model, history) = try makeModel(root)
        await model.refresh()
        model.delete(model.items.filter { $0.name == "a.txt" })
        try await settle { history.canUndo }
        #expect(!exists(file))
        #expect(history.undoActionName == "Move to Trash “a.txt”")
        #expect(await history.undo(trash: model.trash).isEmpty)
        #expect(try read(file) == "one")
        #expect(await history.redo(trash: model.trash).isEmpty)
        #expect(!exists(file))
        #expect(await history.undo(trash: model.trash).isEmpty)
        #expect(try read(file) == "one")
    }

    @Test func permanentDeletionIsLoggedButNotUndoable() async throws {
        let root = try makeFixture()
        defer { try? FileManager.default.removeItem(at: root) }
        try write("one", to: root.appendingPathComponent("a.txt"))
        let (model, history) = try makeModel(root)
        await model.refresh()
        model.deletePermanently(model.items.filter { $0.name == "a.txt" })
        try await settle { !history.entries.isEmpty }
        #expect(history.entries.last?.kind == .deletePermanently)
        #expect(!history.canUndo)
    }

    @Test func newOperationClearsRedo() async throws {
        let root = try makeFixture()
        defer { try? FileManager.default.removeItem(at: root) }
        let (model, history) = try makeModel(root)
        await model.refresh()
        model.createFolder(named: "One")
        await history.undo(trash: model.trash)
        #expect(history.canRedo)
        model.createFolder(named: "Two")
        #expect(!history.canRedo)
    }
}

@Suite(.serialized) @MainActor
struct ConflictPolicyTests {
    private func setUp() throws -> (root: URL, source: URL, destination: URL) {
        let root = try makeFixture()
        let destination = root.appendingPathComponent("dest")
        try FileManager.default.createDirectory(at: destination, withIntermediateDirectories: false)
        let source = root.appendingPathComponent("note.txt")
        try write("incoming", to: source)
        try write("existing", to: destination.appendingPathComponent("note.txt"))
        return (root, source, destination)
    }

    @Test func conflictsAreFoundExceptForInPlaceMovesAndDuplicates() async throws {
        let (root, source, destination) = try setUp()
        defer { try? FileManager.default.removeItem(at: root) }
        let found = await TransferConflicts.find([source], destination: destination, moving: [])
        #expect(found.map(\.existing) == [destination.appendingPathComponent("note.txt")])
        #expect(await TransferConflicts.find([source], destination: root, moving: []).isEmpty)
        #expect(await TransferConflicts.find([source], destination: root, moving: [source]).isEmpty)
    }

    @Test func keepBothIsTheDefault() async throws {
        let (root, source, destination) = try setUp()
        defer { try? FileManager.default.removeItem(at: root) }
        let result = await FileTransferWorker.run([source], destination: destination, moving: [], trash: try fixtureTrash(in: root)) { _ in }
        #expect(result.errors.isEmpty)
        #expect(try read(destination.appendingPathComponent("note.txt")) == "existing")
        #expect(try read(destination.appendingPathComponent("note 1.txt")) == "incoming")
    }

    @Test func replaceTrashesTheExistingItemFirst() async throws {
        let (root, source, destination) = try setUp()
        defer { try? FileManager.default.removeItem(at: root) }
        let result = await FileTransferWorker.run([source], destination: destination, moving: [], policies: [source: .replace],
                                                  trash: try fixtureTrash(in: root)) { _ in }
        #expect(result.errors.isEmpty)
        #expect(try read(destination.appendingPathComponent("note.txt")) == "incoming")
        let replaced = try #require(result.replaced[source])
        #expect(try read(replaced.trashedAt) == "existing")
        #expect(try FileManager.default.contentsOfDirectory(atPath: destination.path) == ["note.txt"])
    }

    @Test func replaceWorksForMoves() async throws {
        let (root, source, destination) = try setUp()
        defer { try? FileManager.default.removeItem(at: root) }
        let result = await FileTransferWorker.run([source], destination: destination, moving: [source], policies: [source: .replace],
                                                  trash: try fixtureTrash(in: root)) { _ in }
        #expect(result.errors.isEmpty)
        #expect(!exists(source))
        #expect(try read(destination.appendingPathComponent("note.txt")) == "incoming")
        #expect(try read(root.appendingPathComponent(".TestTrash/note.txt")) == "existing")
    }

    @Test func replaceRefusesToTrashAFolderHoldingTheSource() async throws {
        let root = try makeFixture()
        defer { try? FileManager.default.removeItem(at: root) }
        let inner = root.appendingPathComponent("x/x")
        try FileManager.default.createDirectory(at: inner, withIntermediateDirectories: true)
        let result = await FileTransferWorker.run([inner], destination: root, moving: [inner], policies: [inner: .replace],
                                                  trash: try fixtureTrash(in: root)) { _ in }
        #expect(result.errors.count == 1)
        #expect(exists(inner))
    }

    @Test func skipLeavesBothUntouched() async throws {
        let (root, source, destination) = try setUp()
        defer { try? FileManager.default.removeItem(at: root) }
        let other = root.appendingPathComponent("other.txt")
        try write("other", to: other)
        let result = await FileTransferWorker.run([source, other], destination: destination, moving: [source, other],
                                                  policies: [source: .skip], trash: try fixtureTrash(in: root)) { _ in }
        #expect(result.skipped == [source])
        #expect(result.processedCount == 2)
        #expect(try read(source) == "incoming")
        #expect(try read(destination.appendingPathComponent("note.txt")) == "existing")
        #expect(try read(destination.appendingPathComponent("other.txt")) == "other")
    }

    @Test func resolverChoicesApplyAndReplaceIsUndoable() async throws {
        let (root, source, destination) = try setUp()
        defer { try? FileManager.default.removeItem(at: root) }
        let history = OperationHistory(fileURL: nil)
        let model = FileExplorerModel(startPath: destination.path, operations: history, trash: try fixtureTrash(in: root))
        var asked: [TransferConflict] = []
        model.conflictResolver = { conflicts in
            asked = conflicts
            return Dictionary(uniqueKeysWithValues: conflicts.map { ($0.source, .replace) })
        }
        await model.refresh()
        model.moveFiles([source], to: destination.path, copy: true)
        try await settle { !model.isTransferring }
        #expect(asked.map(\.source) == [source])
        let target = destination.appendingPathComponent("note.txt")
        #expect(try read(target) == "incoming")
        #expect(await history.undo(trash: model.trash).isEmpty)
        #expect(try read(target) == "existing")
        #expect(try FileManager.default.contentsOfDirectory(atPath: destination.path) == ["note.txt"])
        #expect(await history.redo(trash: model.trash).isEmpty)
        #expect(try read(target) == "incoming")
    }

    @Test func cancellingTheConflictPromptTransfersNothing() async throws {
        let (root, source, destination) = try setUp()
        defer { try? FileManager.default.removeItem(at: root) }
        let model = FileExplorerModel(startPath: destination.path, trash: try fixtureTrash(in: root))
        model.conflictResolver = { _ in nil }
        await model.refresh()
        model.moveFiles([source], to: destination.path, copy: false)
        try await settle { !model.isTransferring }
        #expect(try read(source) == "incoming")
        #expect(try FileManager.default.contentsOfDirectory(atPath: destination.path) == ["note.txt"])
    }
}

@Suite(.serialized) @MainActor
struct TransferQueueTests {
    @Test func transfersStartedDuringATransferAreQueuedAndRunInOrder() async throws {
        let root = try makeFixture()
        defer { try? FileManager.default.removeItem(at: root) }
        let destination = root.appendingPathComponent("dest")
        try FileManager.default.createDirectory(at: destination, withIntermediateDirectories: false)
        let files = try (0..<3).map { index -> URL in
            let url = root.appendingPathComponent("\(index).txt")
            try write("\(index)", to: url)
            return url
        }
        try write("existing", to: destination.appendingPathComponent("0.txt"))
        let model = FileExplorerModel(startPath: destination.path, trash: try fixtureTrash(in: root))
        // Holds the first transfer at its conflict prompt until released.
        var release: CheckedContinuation<Void, Never>?
        model.conflictResolver = { _ in
            await withCheckedContinuation { release = $0 }
            return [:]
        }
        await model.refresh()
        model.moveFiles([files[0]], to: destination.path, copy: false)
        model.moveFiles([files[1]], to: destination.path, copy: false)
        model.moveFiles([files[2]], to: destination.path, copy: false)
        #expect(model.isTransferring)
        #expect(model.queuedTransferCount == 2)
        try await settle { release != nil }
        release?.resume()
        try await settle { !model.isTransferring && model.queuedTransferCount == 0 }
        #expect(Set(try FileManager.default.contentsOfDirectory(atPath: destination.path)) == ["0.txt", "0 1.txt", "1.txt", "2.txt"])
    }

    @Test func clearingTheQueueLeavesTheRunningTransfer() async throws {
        let root = try makeFixture()
        defer { try? FileManager.default.removeItem(at: root) }
        let destination = root.appendingPathComponent("dest")
        try FileManager.default.createDirectory(at: destination, withIntermediateDirectories: false)
        let first = root.appendingPathComponent("a.txt"), second = root.appendingPathComponent("b.txt")
        try write("a", to: first)
        try write("b", to: second)
        try write("existing", to: destination.appendingPathComponent("a.txt"))
        let model = FileExplorerModel(startPath: destination.path, trash: try fixtureTrash(in: root))
        var release: CheckedContinuation<Void, Never>?
        model.conflictResolver = { _ in
            await withCheckedContinuation { release = $0 }
            return [:]
        }
        await model.refresh()
        model.moveFiles([first], to: destination.path, copy: false)
        model.moveFiles([second], to: destination.path, copy: false)
        #expect(model.queuedTransferCount == 1)
        model.clearTransferQueue()
        #expect(model.queuedTransferCount == 0)
        try await settle { release != nil }
        release?.resume()
        try await settle { !model.isTransferring }
        #expect(!exists(first))
        #expect(exists(second))
        #expect(!exists(destination.appendingPathComponent("b.txt")))
    }

    @Test func cancelStopsTheCurrentTransferAndTheQueueContinues() async throws {
        let root = try makeFixture()
        defer { try? FileManager.default.removeItem(at: root) }
        let destination = root.appendingPathComponent("dest")
        try FileManager.default.createDirectory(at: destination, withIntermediateDirectories: false)
        let first = root.appendingPathComponent("a.txt"), second = root.appendingPathComponent("b.txt")
        try write("a", to: first)
        try write("b", to: second)
        try write("existing", to: destination.appendingPathComponent("a.txt"))
        let model = FileExplorerModel(startPath: destination.path, trash: try fixtureTrash(in: root))
        var asked = false
        model.conflictResolver = { _ in
            asked = true
            // Waits like the sheet would, until the transfer is cancelled.
            while !Task.isCancelled { try? await Task.sleep(for: .milliseconds(10)) }
            return nil
        }
        await model.refresh()
        model.moveFiles([first], to: destination.path, copy: false)
        model.moveFiles([second], to: destination.path, copy: false)
        try await settle { asked }
        model.cancelTransfer()
        try await settle { !model.isTransferring }
        #expect(exists(first))
        #expect(exists(destination.appendingPathComponent("b.txt")))
    }
}

@Suite(.serialized) @MainActor
struct OperationHistoryLogTests {
    @Test func logPersistsAndReloads() async throws {
        let root = try makeFixture()
        defer { try? FileManager.default.removeItem(at: root) }
        let file = root.appendingPathComponent("History/OperationHistory.json")
        let history = OperationHistory(fileURL: file)
        await history.loaded()
        history.record(FileOperationRecord(kind: .rename, steps: [.relocate(from: root.appendingPathComponent("a"), to: root.appendingPathComponent("b"))]))
        history.log(.deletePermanently, title: "Delete", paths: ["/x"], errors: ["failed"])
        await history.waitForPendingWrites()
        let reloaded = OperationHistory(fileURL: file)
        await reloaded.loaded()
        #expect(reloaded.entries == history.entries)
        #expect(reloaded.entries.map(\.kind) == [.rename, .deletePermanently])
        #expect(reloaded.entries.last?.errors == ["failed"])
        // Undo itself is not persisted.
        #expect(!reloaded.canUndo)
        reloaded.clearLog()
        await reloaded.waitForPendingWrites()
        let cleared = OperationHistory(fileURL: file)
        await cleared.loaded()
        #expect(cleared.entries.isEmpty)
    }

    @Test func logIsBounded() {
        let history = OperationHistory(fileURL: nil)
        for index in 0..<(OperationHistory.entryLimit + 10) { history.log(.copy, title: "\(index)", paths: []) }
        #expect(history.entries.count == OperationHistory.entryLimit)
        #expect(history.entries.first?.title == "10")
        let many = (0..<200).map { "/\($0)" }
        history.log(.copy, title: "many", paths: many)
        #expect(history.entries.last?.paths.count == OperationHistory.pathLimit + 1)
    }

    @Test func corruptLogIsSetAsideAndStartsEmpty() async throws {
        let root = try makeFixture()
        defer { try? FileManager.default.removeItem(at: root) }
        let file = root.appendingPathComponent("OperationHistory.json")
        try write("{ not json", to: file)
        let history = OperationHistory(fileURL: file)
        await history.loaded()
        #expect(history.entries.isEmpty)
        #expect(exists(file.appendingPathExtension("corrupt")))
        history.log(.copy, title: "after", paths: [])
        await history.waitForPendingWrites()
        let reloaded = OperationHistory(fileURL: file)
        await reloaded.loaded()
        #expect(reloaded.entries.map(\.title) == ["after"])
    }
}

@Suite(.serialized) @MainActor
struct FolderSyncTests {
    private func setDate(_ date: Date, of url: URL) throws {
        try FileManager.default.setAttributes([.modificationDate: date], ofItemAtPath: url.path)
    }

    private func makeFolders() throws -> (root: URL, source: URL, destination: URL) {
        let root = try makeFixture()
        let source = root.appendingPathComponent("source"), destination = root.appendingPathComponent("dest")
        for folder in [source, destination] { try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false) }
        let old = Date(timeIntervalSinceNow: -3600)
        // Same in both.
        try write("same", to: source.appendingPathComponent("same.txt"))
        try write("same", to: destination.appendingPathComponent("same.txt"))
        try setDate(old, of: source.appendingPathComponent("same.txt"))
        try setDate(old, of: destination.appendingPathComponent("same.txt"))
        // Newer in source, same size.
        try write("new!", to: source.appendingPathComponent("newer.txt"))
        try write("old!", to: destination.appendingPathComponent("newer.txt"))
        try setDate(old, of: destination.appendingPathComponent("newer.txt"))
        // Different size, older in source.
        try write("longer text", to: source.appendingPathComponent("size.txt"))
        try write("short", to: destination.appendingPathComponent("size.txt"))
        try setDate(old, of: source.appendingPathComponent("size.txt"))
        // Older in source, same size: left alone.
        try write("aaaa", to: source.appendingPathComponent("destnewer.txt"))
        try write("bbbb", to: destination.appendingPathComponent("destnewer.txt"))
        try setDate(old, of: source.appendingPathComponent("destnewer.txt"))
        // Missing in destination, including a whole folder.
        try write("missing", to: source.appendingPathComponent("missing.txt"))
        let folder = source.appendingPathComponent("folder/inner")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try write("12345", to: folder.appendingPathComponent("deep.txt"))
        // Only in destination.
        try write("extra", to: destination.appendingPathComponent("extra.txt"))
        let extraFolder = destination.appendingPathComponent("extraFolder")
        try FileManager.default.createDirectory(at: extraFolder, withIntermediateDirectories: false)
        try write("x", to: extraFolder.appendingPathComponent("x.txt"))
        // Hidden items are ignored.
        try write("hidden", to: source.appendingPathComponent(".hidden"))
        return (root, source, destination)
    }

    @Test func planListsCopiesUpdatesAndRemovals() async throws {
        let (root, source, destination) = try makeFolders()
        defer { try? FileManager.default.removeItem(at: root) }
        let plan = try #require(try await FolderSync.plan(from: source, to: destination))
        #expect(plan.items(.copy).map(\.relativePath) == ["folder", "missing.txt"])
        #expect(plan.items(.update).map(\.relativePath) == ["newer.txt", "size.txt"])
        #expect(plan.items(.remove).map(\.relativePath) == ["extra.txt", "extraFolder"])
        #expect(plan.size(.copy) == 12)
        #expect(plan.items(.copy).first?.isDirectory == true)
    }

    @Test func planRejectsOverlappingFolders() async throws {
        let root = try makeFixture()
        defer { try? FileManager.default.removeItem(at: root) }
        let inside = root.appendingPathComponent("inside")
        try FileManager.default.createDirectory(at: inside, withIntermediateDirectories: false)
        await #expect(throws: (any Error).self) { try await FolderSync.plan(from: root, to: inside) }
        await #expect(throws: (any Error).self) { try await FolderSync.plan(from: inside, to: root) }
        await #expect(throws: (any Error).self) { try await FolderSync.plan(from: root, to: root) }
    }

    @Test func applyCopiesAndUpdatesAndRemovesOnlyWhenAsked() async throws {
        let (root, source, destination) = try makeFolders()
        defer { try? FileManager.default.removeItem(at: root) }
        let trash = try fixtureTrash(in: root)
        let plan = try #require(try await FolderSync.plan(from: source, to: destination))
        let outcome = await FolderSync.apply(plan.items, from: source, to: destination, includeRemovals: false, trash: trash) { _ in }
        #expect(outcome.errors.isEmpty)
        #expect(outcome.completed == 4)
        #expect(try read(destination.appendingPathComponent("newer.txt")) == "new!")
        #expect(try read(destination.appendingPathComponent("size.txt")) == "longer text")
        #expect(try read(destination.appendingPathComponent("folder/inner/deep.txt")) == "12345")
        #expect(try read(destination.appendingPathComponent("destnewer.txt")) == "bbbb")
        #expect(exists(destination.appendingPathComponent("extra.txt")))
        #expect(try read(root.appendingPathComponent(".TestTrash/newer.txt")) == "old!")
        #expect(!(try FileManager.default.contentsOfDirectory(atPath: destination.path)).contains { $0.hasPrefix(".winfinder") })
        let after = try #require(try await FolderSync.plan(from: source, to: destination))
        #expect(after.items.map(\.action) == [.remove, .remove])

        // The sync is reversible like any other operation.
        let undone = OperationReversal.apply(FileOperationRecord(kind: .sync, steps: outcome.steps), .undo, trash: trash)
        #expect(undone.errors.isEmpty)
        #expect(try read(destination.appendingPathComponent("newer.txt")) == "old!")
        #expect(!exists(destination.appendingPathComponent("folder")))
    }

    @Test func applyWithRemovalsTrashesExtraItems() async throws {
        let (root, source, destination) = try makeFolders()
        defer { try? FileManager.default.removeItem(at: root) }
        let plan = try #require(try await FolderSync.plan(from: source, to: destination))
        let outcome = await FolderSync.apply(plan.items, from: source, to: destination, includeRemovals: true,
                                             trash: try fixtureTrash(in: root)) { _ in }
        #expect(outcome.errors.isEmpty)
        #expect(!exists(destination.appendingPathComponent("extra.txt")))
        #expect(exists(root.appendingPathComponent(".TestTrash/extraFolder/x.txt")))
        let after = try #require(try await FolderSync.plan(from: source, to: destination))
        #expect(after.items.isEmpty)
    }

    @Test func applyStopsWhenCancelled() async throws {
        let (root, source, destination) = try makeFolders()
        defer { try? FileManager.default.removeItem(at: root) }
        let plan = try #require(try await FolderSync.plan(from: source, to: destination))
        let trash = try fixtureTrash(in: root)
        let task = Task {
            withUnsafeCurrentTask { $0?.cancel() }
            return await FolderSync.apply(plan.items, from: source, to: destination, includeRemovals: true, trash: trash) { _ in }
        }
        let outcome = await task.value
        #expect(outcome.wasCancelled)
        #expect(outcome.completed == 0)
        #expect(!exists(destination.appendingPathComponent("missing.txt")))
    }
}
