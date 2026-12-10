import Foundation
import Testing
@testable import Win_Finder

@Suite(.serialized) @MainActor
struct FolderCustomizationStoreTests {
    private func folder(_ name: String, in root: URL) throws -> URL {
        let url = root.appendingPathComponent(name)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    @Test func customizationsPersistAndReload() async throws {
        let root = try makeFixture()
        defer { try? FileManager.default.removeItem(at: root) }
        let file = root.appendingPathComponent("Store/FolderCustomizations.json")
        let projects = try folder("Projects", in: root)
        let store = FolderCustomizationStore(fileURL: file)
        await store.load()
        var custom = FolderCustomization()
        custom.displayName = "  Work  "
        custom.symbol = "briefcase"
        custom.color = .blue
        custom.details = "Client work"
        custom.sortKey = FileSort.Key.dateModified.rawValue
        custom.sortAscending = false
        custom.viewMode = BrowserViewMode.icons.rawValue
        try await store.save(custom, for: projects)
        await store.flush()
        #expect(store.customization(for: projects.path)?.displayName == "Work")

        let reloaded = FolderCustomizationStore(fileURL: file)
        await reloaded.load()
        let loaded = try #require(reloaded.customization(for: projects.path))
        #expect(loaded.displayName == "Work")
        #expect(loaded.symbol == "briefcase")
        #expect(loaded.color == .blue)
        #expect(loaded.details == "Client work")
        #expect(loaded.sort == FileSort(key: .dateModified, ascending: false))
        #expect(loaded.viewMode == "icons")
    }

    @Test func savingBeforeLoadingKeepsExistingEntries() async throws {
        let root = try makeFixture()
        defer { try? FileManager.default.removeItem(at: root) }
        let file = root.appendingPathComponent("FolderCustomizations.json")
        let first = try folder("First", in: root)
        let second = try folder("Second", in: root)
        let store = FolderCustomizationStore(fileURL: file)
        try await store.save(FolderCustomization(displayName: "One"), for: first)
        await store.flush()
        let next = FolderCustomizationStore(fileURL: file)
        try await next.save(FolderCustomization(displayName: "Two"), for: second)
        await next.flush()
        let reloaded = FolderCustomizationStore(fileURL: file)
        await reloaded.load()
        #expect(reloaded.customization(for: first.path)?.displayName == "One")
        #expect(reloaded.customization(for: second.path)?.displayName == "Two")
    }

    @Test func emptyCustomizationAndResetRemoveTheEntry() async throws {
        let root = try makeFixture()
        defer { try? FileManager.default.removeItem(at: root) }
        let file = root.appendingPathComponent("FolderCustomizations.json")
        let projects = try folder("Projects", in: root)
        let store = FolderCustomizationStore(fileURL: file)
        await store.load()
        try await store.save(FolderCustomization(displayName: "Work"), for: projects)
        try await store.save(FolderCustomization(displayName: "   ", symbol: "not.a.listed.symbol"), for: projects)
        #expect(store.customization(for: projects.path) == nil)
        try await store.save(FolderCustomization(color: .red), for: projects)
        await store.reset(projects.path)
        await store.flush()
        let reloaded = FolderCustomizationStore(fileURL: file)
        await reloaded.load()
        #expect(reloaded.entries.isEmpty)
    }

    @Test func renamedFolderKeepsItsCustomizationAndDeletedOnesAreDropped() async throws {
        let root = try makeFixture()
        defer { try? FileManager.default.removeItem(at: root) }
        let file = root.appendingPathComponent("FolderCustomizations.json")
        let old = try folder("Old Name", in: root)
        let gone = try folder("Gone", in: root)
        let store = FolderCustomizationStore(fileURL: file)
        await store.load()
        try await store.save(FolderCustomization(displayName: "Kept"), for: old)
        try await store.save(FolderCustomization(displayName: "Lost"), for: gone)
        await store.flush()

        let renamed = root.appendingPathComponent("New Name")
        try FileManager.default.moveItem(at: old, to: renamed)
        try FileManager.default.removeItem(at: gone)
        #expect(await store.cleanUp() == 1)
        #expect(store.customization(for: renamed.path)?.displayName == "Kept")
        #expect(store.customization(for: old.path) == nil)

        // Loading re-resolves too.
        let renamedAgain = root.appendingPathComponent("Third Name")
        try FileManager.default.moveItem(at: renamed, to: renamedAgain)
        await store.flush()
        let reloaded = FolderCustomizationStore(fileURL: file)
        await reloaded.load()
        #expect(reloaded.customization(for: renamedAgain.path)?.displayName == "Kept")
        #expect(reloaded.entries.count == 1)
    }

    @Test func corruptFileIsSetAsideAndDamagedEntriesSkipped() async throws {
        let root = try makeFixture()
        defer { try? FileManager.default.removeItem(at: root) }
        let file = root.appendingPathComponent("FolderCustomizations.json")
        try Data("{ not json".utf8).write(to: file)
        let store = FolderCustomizationStore(fileURL: file)
        await store.load()
        #expect(store.entries.isEmpty)
        #expect(store.isLoaded)
        // The unreadable file is kept, not overwritten.
        let backup = root.appendingPathComponent("FolderCustomizations (unreadable).json")
        #expect(try Data(contentsOf: backup) == Data("{ not json".utf8))

        // One damaged entry does not lose the valid ones.
        let projects = try folder("Projects", in: root)
        try await store.save(FolderCustomization(displayName: "Work"), for: projects)
        await store.flush()
        var array = try #require(JSONSerialization.jsonObject(with: Data(contentsOf: file)) as? [Any])
        array.append(["path": 42])
        try JSONSerialization.data(withJSONObject: array).write(to: file)
        let reloaded = FolderCustomizationStore(fileURL: file)
        await reloaded.load()
        #expect(reloaded.customization(for: projects.path)?.displayName == "Work")
        #expect(reloaded.entries.count == 1)
    }

    @Test func navigatingAppliesTheFolderDefaults() async throws {
        let root = try makeFixture()
        defer { try? FileManager.default.removeItem(at: root) }
        let (defaults, _) = makeDefaults()
        // No file: nothing is written outside the fixture.
        let session = BrowserSession(services: AppServices(defaults: defaults, folderCustomizationsFile: nil))
        let projects = try folder("Projects", in: root)
        let plain = try folder("Plain", in: root)
        try await session.folderCustomizations.save(
            FolderCustomization(displayName: "Work", details: "Notes", sortKey: "size", sortAscending: false, viewMode: "icons"),
            for: projects)
        session.viewMode = .list
        #expect(session.model.navigate(to: projects.path))
        session.applyFolderCustomization(for: session.model.currentPath)
        #expect(session.model.sort == FileSort(key: .size, ascending: false))
        #expect(session.viewMode == .icons)
        #expect(session.folderToolsTitle == "Work")
        #expect(session.folderToolsSubtitle == "Notes")
        #expect(session.folderToolsTarget?.path == projects.path)
        // A folder without customization leaves the window as it is.
        #expect(session.model.navigate(to: plain.path))
        session.applyFolderCustomization(for: session.model.currentPath)
        #expect(session.viewMode == .icons)
        #expect(session.folderToolsTitle == nil)
    }
}

@Suite(.serialized) @MainActor
struct FolderStructureTests {
    @Test func outlineParsesNestingWithTabsAndSpaces() {
        let outline = FolderStructure.parse("Project\n  Docs\n    Drafts\n\tSource\n\n\t\tTests\nArchive\nProject\n  Extra\n")
        #expect(outline.problems.isEmpty)
        #expect(outline.nodes == [
            .init(name: "Project", children: [
                .init(name: "Docs", children: [.init(name: "Drafts")]),
                .init(name: "Source", children: [.init(name: "Tests")]),
                .init(name: "Extra"),
            ]),
            .init(name: "Archive"),
        ])
        #expect(outline.folderCount == 7)
        #expect(FolderStructure.lines(for: outline.nodes).map(\.depth) == [0, 1, 2, 1, 2, 1, 0])
    }

    @Test func outlineRejectsUnsafeNamesAndBadIndentation() {
        let outline = FolderStructure.parse("Good\n..\n/etc\na/b\n   Odd\n      TooDeep\n.\n  Child\n")
        #expect(outline.problems.map(\.line) == [2, 3, 4, 5, 6, 7])
        #expect(outline.nodes == [.init(name: "Good", children: [.init(name: "Child")])])
        #expect(FolderStructure.parse("  Starts Indented").problems.map(\.line) == [1])
        #expect(FolderStructure.parse("\n \n").nodes.isEmpty)
    }

    @Test func creationReusesFoldersAndNeverOverwritesFiles() async throws {
        let root = try makeFixture()
        defer { try? FileManager.default.removeItem(at: root) }
        try FileManager.default.createDirectory(at: root.appendingPathComponent("A"), withIntermediateDirectories: false)
        try Data("keep".utf8).write(to: root.appendingPathComponent("B"))
        let outline = FolderStructure.parse("A\n  A1\nB\n  B1\nC\n")
        let result = await FolderStructure.create(outline.nodes, in: root)
        #expect(result.created == 2)   // A/A1 and C
        #expect(result.reused == 1)    // A
        #expect(result.failures.count == 1)  // B is a file
        #expect(try String(contentsOf: root.appendingPathComponent("B"), encoding: .utf8) == "keep")
        #expect(DirectoryLister.isDirectory(atPath: root.appendingPathComponent("A/A1").path))
        #expect(DirectoryLister.isDirectory(atPath: root.appendingPathComponent("C").path))
        #expect(!FileManager.default.fileExists(atPath: root.appendingPathComponent("B1").path))
    }

    @Test func structureCopyReplicatesFoldersWithoutFiles() async throws {
        let root = try makeFixture()
        defer { try? FileManager.default.removeItem(at: root) }
        let source = root.appendingPathComponent("Source")
        let fm = FileManager.default
        try fm.createDirectory(at: source.appendingPathComponent("Docs/Old"), withIntermediateDirectories: true)
        try fm.createDirectory(at: source.appendingPathComponent("Media"), withIntermediateDirectories: true)
        try fm.createDirectory(at: source.appendingPathComponent(".hidden"), withIntermediateDirectories: true)
        try fm.createDirectory(at: source.appendingPathComponent("Tool.app/Contents"), withIntermediateDirectories: true)
        try Data("x".utf8).write(to: source.appendingPathComponent("Docs/file.txt"))
        try fm.createSymbolicLink(at: source.appendingPathComponent("Link"), withDestinationURL: source.appendingPathComponent("Media"))

        let tree = try #require(await FolderStructure.subfolders(of: source))
        #expect(tree == [.init(name: "Docs", children: [.init(name: "Old")]), .init(name: "Media")])

        let destination = root.appendingPathComponent("Destination")
        try fm.createDirectory(at: destination.appendingPathComponent("Source/Media"), withIntermediateDirectories: true)
        let result = await FolderStructure.create([.init(name: "Source", children: tree)], in: destination)
        #expect(result.created == 2)
        #expect(result.reused == 2)
        #expect(result.failures.isEmpty)
        #expect(DirectoryLister.isDirectory(atPath: destination.appendingPathComponent("Source/Docs/Old").path))
        #expect(!fm.fileExists(atPath: destination.appendingPathComponent("Source/Docs/file.txt").path))
    }
}

@Suite(.serialized) @MainActor
struct FolderFinderTests {
    private func write(_ name: String, bytes: Int, in root: URL, modified: Date? = nil) throws -> URL {
        let url = root.appendingPathComponent(name)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(repeating: UInt8(name.count % 256), count: bytes).write(to: url)
        if let modified { try FileManager.default.setAttributes([.modificationDate: modified], ofItemAtPath: url.path) }
        return url
    }

    @Test func largeRecentAndOldFilesAreFoundRecursively() async throws {
        let root = try makeFixture()
        defer { try? FileManager.default.removeItem(at: root) }
        let now = Date()
        let big = try write("sub/big.bin", bytes: 4096, in: root, modified: now.addingTimeInterval(-400 * 86400))
        let small = try write("small.txt", bytes: 10, in: root, modified: now.addingTimeInterval(-3600))
        _ = try write(".hidden.bin", bytes: 8192, in: root)

        let large = try #require(await FolderFinder.scan(root, for: .largeFiles(minimumSize: 2048), now: now))
        #expect(large.matches.map(\.url.lastPathComponent) == [big.lastPathComponent])
        let recent = try #require(await FolderFinder.scan(root, for: .recentlyModified(days: 1), now: now))
        #expect(recent.matches.map(\.url.lastPathComponent) == [small.lastPathComponent])
        let old = try #require(await FolderFinder.scan(root, for: .oldFiles(days: 365), now: now))
        #expect(old.matches.map(\.url.lastPathComponent) == [big.lastPathComponent])
        #expect(old.matches.first?.item.size == 4096)
    }

    @Test func emptyFoldersAndDuplicatesAreFound() async throws {
        let root = try makeFixture()
        defer { try? FileManager.default.removeItem(at: root) }
        let fm = FileManager.default
        try fm.createDirectory(at: root.appendingPathComponent("Empty/Nested Empty"), withIntermediateDirectories: true)
        try Data().write(to: root.appendingPathComponent("Empty/Nested Empty/.DS_Store"))
        try fm.createDirectory(at: root.appendingPathComponent("Full"), withIntermediateDirectories: true)
        try Data("same".utf8).write(to: root.appendingPathComponent("Full/a.txt"))
        try Data("same".utf8).write(to: root.appendingPathComponent("b.txt"))
        try Data("diff".utf8).write(to: root.appendingPathComponent("c.txt"))

        let empty = try #require(await FolderFinder.scan(root, for: .emptyFolders))
        #expect(empty.matches.map(\.url.lastPathComponent) == ["Nested Empty"])

        let duplicates = try #require(await FolderFinder.scan(root, for: .duplicates))
        #expect(Set(duplicates.matches.map(\.url.lastPathComponent)) == ["a.txt", "b.txt"])
        #expect(Set(duplicates.matches.compactMap(\.group)) == [1])
        // Clean Folder still proposes only the extra copy.
        let candidates = try #require(await FolderAnalysis.analyze(root))
        #expect(candidates.filter { $0.category == .duplicates }.map(\.url.lastPathComponent) == ["a.txt"])
    }

    @Test func cancelledScanReturnsNil() async throws {
        let root = try makeFixture()
        defer { try? FileManager.default.removeItem(at: root) }
        _ = try write("a.txt", bytes: 1, in: root)
        let task = Task { await FolderFinder.scan(root, for: .largeFiles(minimumSize: 0)) }
        task.cancel()
        #expect(await task.value == nil)
    }
}

@Suite(.serialized) @MainActor
struct FolderSizeTests {
    @Test func cacheIsBoundedAndKeyedByModificationDate() {
        let cache = FolderSizeCache(capacity: 2)
        let date = Date(timeIntervalSince1970: 100)
        cache.store(1, forPath: "/a", modified: date)
        cache.store(2, forPath: "/b", modified: date)
        _ = cache.size(forPath: "/a", modified: date)   // /a is now the most recent
        cache.store(3, forPath: "/c", modified: date)
        #expect(cache.count == 2)
        #expect(cache.size(forPath: "/b", modified: date) == nil)
        #expect(cache.size(forPath: "/a", modified: date) == 1)
        #expect(cache.size(forPath: "/a", modified: date.addingTimeInterval(1)) == nil)
        cache.store(9, forPath: "/a", modified: date.addingTimeInterval(1))
        #expect(cache.count == 2)
        #expect(cache.size(forPath: "/a", modified: date) == nil)
    }

    @Test func loaderMeasuresFoldersOnlyWhenEnabled() async throws {
        let root = try makeFixture()
        defer { try? FileManager.default.removeItem(at: root) }
        let folder = root.appendingPathComponent("Folder")
        try FileManager.default.createDirectory(at: folder.appendingPathComponent("Inner"), withIntermediateDirectories: true)
        try Data(count: 1000).write(to: folder.appendingPathComponent("Inner/x.bin"))
        try Data(count: 500).write(to: folder.appendingPathComponent("y.bin"))
        let rows = try await DirectoryLister.contents(of: root)
        let item = try #require(rows.first)
        let loader = FolderSizeLoader(cache: FolderSizeCache(capacity: 10))
        var reported: [URL] = []
        loader.onSize = { reported.append($0) }

        #expect(loader.update(rows: rows, enabled: false) == false)
        #expect(loader.text(for: item) == "")
        #expect(loader.update(rows: rows, enabled: true))
        #expect(loader.text(for: item) == "…")
        await loader.waitUntilIdle()
        #expect(loader.size(of: item) == 1500)
        #expect(reported == [item.url])
        // Same rows again: nothing restarts.
        #expect(loader.update(rows: rows, enabled: true) == false)
        #expect(loader.update(rows: rows, enabled: false))
        #expect(loader.text(for: item) == "")
    }
}
