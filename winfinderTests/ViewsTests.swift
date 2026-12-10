import Foundation
import Testing
@testable import Win_Finder

private func waitUntil(_ done: () -> Bool) async throws {
    for _ in 0..<300 where !done() { try await Task.sleep(for: .milliseconds(20)) }
}

private func item(_ path: String, directory: Bool) -> FileItem {
    FileItem(url: URL(fileURLWithPath: path), name: (path as NSString).lastPathComponent,
             modificationDate: .distantPast, size: 0, isDirectory: directory)
}

@Suite @MainActor
struct GridNavigationTests {
    @Test func columnCountMatchesAnAdaptiveGrid() {
        // 108-pt cells, 8-pt spacing, 12-pt padding: (width - 24 + 8) / 116.
        #expect(GridNavigation.columnCount(width: 600, minimumCellWidth: 108, spacing: 8, padding: 12) == 5)
        #expect(GridNavigation.columnCount(width: 596, minimumCellWidth: 108, spacing: 8, padding: 12) == 5)
        #expect(GridNavigation.columnCount(width: 595, minimumCellWidth: 108, spacing: 8, padding: 12) == 4)
        #expect(GridNavigation.columnCount(width: 50, minimumCellWidth: 108, spacing: 8, padding: 12) == 1)
        #expect(GridNavigation.columnCount(width: 0, minimumCellWidth: 108, spacing: 8, padding: 12) == 1)
    }

    @Test func rowMovesStepByColumnCount() {
        // 10 items in rows of 4: 0-3, 4-7, 8-9.
        #expect(GridNavigation.index(movingRows: 1, from: 1, columns: 4, count: 10) == 5)
        #expect(GridNavigation.index(movingRows: -1, from: 5, columns: 4, count: 10) == 1)
        // Past the last row lands on the last item; above the first stays put.
        #expect(GridNavigation.index(movingRows: 1, from: 7, columns: 4, count: 10) == 9)
        #expect(GridNavigation.index(movingRows: -1, from: 2, columns: 4, count: 10) == 2)
        // Without a selection, down starts at the top and up at the bottom.
        #expect(GridNavigation.index(movingRows: 1, from: nil, columns: 4, count: 10) == 0)
        #expect(GridNavigation.index(movingRows: -1, from: nil, columns: 4, count: 10) == 9)
        #expect(GridNavigation.index(movingRows: 1, from: 0, columns: 4, count: 0) == nil)
    }

    @Test func linearMovesClamp() {
        #expect(GridNavigation.index(moving: 1, from: 3, count: 4) == 3)
        #expect(GridNavigation.index(moving: -1, from: 0, count: 4) == 0)
        #expect(GridNavigation.index(moving: 1, from: nil, count: 4) == 0)
        #expect(GridNavigation.index(moving: -1, from: nil, count: 4) == 3)
        #expect(GridNavigation.index(moving: 1, from: 9, count: 4) == 0)
    }

    @Test func viewModeCommandsAndShortcuts() throws {
        #expect(BrowserViewMode.allCases == [.list, .icons, .columns, .gallery])
        #expect(try #require(CommandRegistry.command("view.asColumns")).shortcutDescription == "⌘3")
        #expect(try #require(CommandRegistry.command("view.asGallery")).shortcutDescription == "⌘4")
        #expect(try #require(CommandRegistry.command("view.splitView")).shortcutDescription == "⌥⌘S")
    }
}

@Suite @MainActor
struct ColumnTrailTests {
    @Test func selectingBuildsAndTruncatesTheTrail() {
        var trail = ColumnTrail(root: URL(fileURLWithPath: "/r"))
        #expect(trail.folders.map(\.path) == ["/r"])
        trail.select(item("/r/a", directory: true), inColumn: 0)
        trail.select(item("/r/a/b", directory: true), inColumn: 1)
        trail.select(item("/r/a/b/c.txt", directory: false), inColumn: 2)
        #expect(trail.folders.map(\.path) == ["/r", "/r/a", "/r/a/b"])
        #expect(trail.previewItem?.name == "c.txt")
        #expect(trail.column(listing: "/r/a/b") == 2)
        #expect(trail.column(listing: "/r/a/b/") == 2)
        #expect(trail.column(listing: "/elsewhere") == nil)

        // Choosing another item in an earlier column drops the columns after it.
        trail.select(item("/r/x.txt", directory: false), inColumn: 0)
        #expect(trail.folders.map(\.path) == ["/r"])
        #expect(trail.previewItem?.name == "x.txt")

        // A column beyond the trail cannot be selected in.
        trail.select(item("/r/q", directory: true), inColumn: 3)
        #expect(trail.selections.map(\.name) == ["x.txt"])
    }

    @Test func clearingAndListingUpdates() {
        var trail = ColumnTrail(root: URL(fileURLWithPath: "/r"))
        trail.select(item("/r/a", directory: true), inColumn: 0)
        trail.select(item("/r/a/b", directory: true), inColumn: 1)
        trail.clearSelection(fromColumn: 1)
        #expect(trail.folders.map(\.path) == ["/r", "/r/a"])

        trail.select(item("/r/a/b", directory: true), inColumn: 1)
        // Still listed: kept. Gone from its folder: the trail ends before it.
        trail.update(column: 0, listing: [item("/r/a", directory: true)])
        #expect(trail.selections.count == 2)
        trail.update(column: 1, listing: [item("/r/a/other", directory: true)])
        #expect(trail.folders.map(\.path) == ["/r", "/r/a"])

        trail.reset(to: URL(fileURLWithPath: "/s"))
        #expect(trail.folders.map(\.path) == ["/s"])
        #expect(trail.selections.isEmpty)
    }
}

@Suite(.serialized) @MainActor
struct ColumnBrowserStateTests {
    @Test func windowModelFollowsTheFocusedColumn() async throws {
        let root = try makeFixture().resolvingSymlinksInPath()
        defer { try? FileManager.default.removeItem(at: root) }
        let folder = root.appendingPathComponent("Folder")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try Data("x".utf8).write(to: folder.appendingPathComponent("inner.txt"))
        try Data("y".utf8).write(to: root.appendingPathComponent("z.txt"))
        let model = FileExplorerModel(startPath: root.path)
        await model.refresh()

        let state = ColumnBrowserState(model: model)
        defer { state.stop() }
        state.start()
        try await waitUntil { state.listing(for: root).isLoaded }
        // Folders first, as in the list.
        #expect(state.listing(for: root).items.map(\.name) == ["Folder", "z.txt"])

        #expect(state.moveSelection(by: 1))
        #expect(state.trail.selection(inColumn: 0)?.name == "Folder")
        #expect(model.selection.map(\.lastPathComponent) == ["Folder"])
        #expect(state.folders.count == 2)
        try await waitUntil { state.listing(for: state.folders[1]).isLoaded }
        #expect(state.listing(for: state.folders[1]).items.map(\.name) == ["inner.txt"], "\(state.folders) \(state.listings.keys)")

        // Right enters the folder: the window's folder follows the focused column.
        #expect(state.moveIntoSelection())
        #expect(state.focusedColumn == 1)
        #expect(state.trail.previewItem?.name == "inner.txt")
        #expect(URL(fileURLWithPath: model.currentPath).standardizedFileURL.path == folder.standardizedFileURL.path)
        #expect(model.selection.map(\.lastPathComponent) == ["inner.txt"])
        #expect(state.focusedItems.map(\.name) == ["inner.txt"])

        // Left goes back, keeping the folder selected.
        #expect(state.moveBack())
        #expect(state.focusedColumn == 0)
        #expect(model.currentURL.standardizedFileURL.path == root.standardizedFileURL.path)
        #expect(state.trail.selection(inColumn: 0)?.name == "Folder")
        #expect(!state.moveBack())

        // Navigating elsewhere starts a new trail there.
        model.navigate(to: folder.path)
        state.syncWithModelLocation()
        #expect(state.focusedColumn == 1)
        model.navigate(to: NSTemporaryDirectory())
        state.syncWithModelLocation()
        #expect(state.folders.count == 1)
        #expect(state.focusedColumn == 0)
    }
}

@Suite(.serialized) @MainActor
struct SplitViewTests {
    private func select(_ name: String, in model: FileExplorerModel) {
        model.selection = Set(model.displayed.filter { $0.name == name }.map(\.url))
        #expect(model.selection.count == 1, "\(name) is not listed")
    }

    @Test func paneCommandsCopyMoveAndSwap() async throws {
        let left = try makeFixture()
        let right = try makeFixture()
        defer {
            try? FileManager.default.removeItem(at: left)
            try? FileManager.default.removeItem(at: right)
        }
        try Data("a".utf8).write(to: left.appendingPathComponent("a.txt"))
        try Data("b".utf8).write(to: left.appendingPathComponent("b.txt"))
        let (defaults, _) = makeDefaults()
        let services = AppServices(defaults: defaults)
        let primary = BrowserSession(services: services)
        let pane = BrowserSession(services: services)
        _ = primary.model.navigate(to: left.path)
        _ = pane.model.navigate(to: right.path)
        await primary.model.refresh()
        await pane.model.refresh()

        let copy = try #require(CommandRegistry.command("view.copyToOtherPane"))
        let move = try #require(CommandRegistry.command("view.moveToOtherPane"))
        let swap = try #require(CommandRegistry.command("view.swapPanes"))
        select("a.txt", in: primary.model)
        // Hidden split view: nothing to copy to.
        #expect(!copy.isEnabled(primary))
        #expect(!swap.isEnabled(primary))

        let split = primary.splitView
        split.primary = primary
        pane.splitView = split
        split.isShown = true
        split.attach(pane)
        defer { split.detach() }
        #expect(copy.isEnabled(primary))
        #expect(split.otherPane(for: primary) === pane)

        CommandRegistry.run(copy, in: primary, defaults: defaults)
        #expect(primary.model.isTransferring)
        try await waitUntil { !primary.model.isTransferring }
        #expect(primary.model.operationError == nil)
        #expect(try String(contentsOf: right.appendingPathComponent("a.txt"), encoding: .utf8) == "a")
        #expect(FileManager.default.fileExists(atPath: left.appendingPathComponent("a.txt").path))

        // Working in the second pane clears the first pane's selection, and the
        // window's commands then act on the second pane.
        await pane.model.refresh()
        split.setSecondaryActive(true)
        #expect(primary.model.selection.isEmpty)
        select("a.txt", in: pane.model)
        #expect(split.sourcePane(for: primary) === pane)
        CommandRegistry.run(copy, in: primary, defaults: defaults)
        // The name is taken, so the transfer asks before continuing; keep both.
        try await waitUntil { pane.transferConflictRequest != nil }
        let request = try #require(pane.transferConflictRequest)
        pane.finishConflicts(request, with: Dictionary(uniqueKeysWithValues:
            request.conflicts.map { ($0.source, ConflictPolicy.keepBoth) }))
        try await waitUntil { !pane.model.isTransferring }
        // The name was taken, so the copy got a free one instead of overwriting.
        #expect(Set(try FileManager.default.contentsOfDirectory(atPath: left.path)) == ["a.txt", "a 1.txt", "b.txt"])

        // Move from the first pane's own selection.
        split.setSecondaryActive(false)
        #expect(pane.model.selection.isEmpty)
        await primary.model.refresh()
        select("b.txt", in: primary.model)
        CommandRegistry.run(move, in: primary, defaults: defaults)
        try await waitUntil { !primary.model.isTransferring }
        #expect(!FileManager.default.fileExists(atPath: left.appendingPathComponent("b.txt").path))
        #expect(FileManager.default.fileExists(atPath: right.appendingPathComponent("b.txt").path))

        CommandRegistry.run(swap, in: primary, defaults: defaults)
        #expect(primary.model.currentPath == right.path)
        #expect(pane.model.currentPath == left.path)

        // Moving into the folder the items are already in is refused.
        _ = pane.model.navigate(to: right.path)
        await primary.model.refresh()
        select("a.txt", in: primary.model)
        #expect(!move.isEnabled(primary))
        #expect(copy.isEnabled(primary))

        split.isShown = false
        #expect(!copy.isEnabled(primary))
    }
}
