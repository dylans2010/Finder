import AppKit
import Foundation
import SwiftUI
import Testing
@testable import Win_Finder

@Suite @MainActor
struct CommandRegistryTests {
    @Test func identifiersAndShortcutsAreUnique() {
        let commands = CommandRegistry.all
        #expect(Set(commands.map(\.id)).count == commands.count)
        let shortcuts = commands.compactMap(\.shortcutDescription)
        let duplicates = Dictionary(grouping: shortcuts, by: { $0 }).filter { $1.count > 1 }.keys
        #expect(duplicates.isEmpty, "conflicting shortcuts: \(duplicates.sorted())")
        // Shortcuts owned by the system or by the Edit menu must stay free.
        for reserved in ["⌘C", "⌘X", "⌘V", "⌘A", "⌘N", "⌘W", "⌘Q", "⌘,", "⇧⌘.", "⌘Z"] {
            #expect(!shortcuts.contains(reserved), "\(reserved) is reserved")
        }
    }

    @Test func disabledCommandsDoNotRun() async throws {
        let root = try makeFixture()
        defer { try? FileManager.default.removeItem(at: root) }
        try Data("x".utf8).write(to: root.appendingPathComponent("a.txt"))
        let (defaults, suite) = makeDefaults()
        defer { defaults.removePersistentDomain(forName: suite) }
        let session = BrowserSession(services: AppServices(defaults: defaults))
        _ = session.model.navigate(to: root.path)
        await session.model.refresh()

        let rename = try #require(CommandRegistry.command("file.rename"))
        #expect(!rename.isEnabled(session))
        CommandRegistry.run(rename, in: session, defaults: defaults)
        #expect(session.renameRequest == nil)

        session.model.selection = [session.model.displayed[0].url]
        #expect(rename.isEnabled(session))
        CommandRegistry.run(rename, in: session, defaults: defaults)
        #expect(session.renameRequest == session.model.displayed[0].url)

        // Folder-only and archive-only commands stay disabled for a text file.
        #expect(try !#require(CommandRegistry.command("file.openInNewTab")).isEnabled(session))
        #expect(try !#require(CommandRegistry.command("file.extract")).isEnabled(session))
    }

    @Test func shortcutDescriptionsUseStandardSymbols() throws {
        #expect(try #require(CommandRegistry.command("go.folder")).shortcutDescription == "⇧⌘G")
        #expect(try #require(CommandRegistry.command("go.downloads")).shortcutDescription == "⌥⌘L")
        #expect(try #require(CommandRegistry.command("file.rename")).shortcutDescription == "F2")
        #expect(try #require(CommandRegistry.command("go.up")).shortcutDescription == "⌘↑")
    }
}

@Suite @MainActor
struct NavigationInputTests {
    @Test func pathsResolveFromEveryInputForm() {
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        #expect(PathResolver.resolve("/usr/../usr/bin", relativeTo: "/tmp") == "/usr/bin")
        #expect(PathResolver.resolve("~/Documents", relativeTo: "/tmp") == home + "/Documents")
        #expect(PathResolver.resolve("sub/dir", relativeTo: "/base") == "/base/sub/dir")
        #expect(PathResolver.resolve("..", relativeTo: "/base/child") == "/base")
        #expect(PathResolver.resolve("file:///Applications/My%20App", relativeTo: "/tmp") == "/Applications/My App")
        #expect(PathResolver.resolve("   ", relativeTo: "/tmp") == nil)
    }

    @Test func suggestionsCompleteTheLastComponent() async throws {
        let root = try makeFixture()
        defer { try? FileManager.default.removeItem(at: root) }
        for name in ["Alpha", "alpine", "Beta"] {
            try FileManager.default.createDirectory(at: root.appendingPathComponent(name), withIntermediateDirectories: false)
        }
        try Data().write(to: root.appendingPathComponent("alfile.txt"))
        let names = { (paths: [String]) in paths.map { ($0 as NSString).lastPathComponent } }
        #expect(names(await PathResolver.suggestions(for: root.path + "/al", relativeTo: "/")) == ["Alpha", "alpine"])
        #expect(names(await PathResolver.suggestions(for: root.path + "/", relativeTo: "/")) == ["Alpha", "alpine", "Beta"])
        #expect(names(await PathResolver.suggestions(for: "be", relativeTo: root.path)) == ["Beta"])
        #expect(await PathResolver.suggestions(for: root.path + "/missing/x", relativeTo: "/").isEmpty)
    }

    @Test func pathFormats() {
        let url = URL(fileURLWithPath: "/base/dir/it's a file.tar.gz")
        let base = URL(fileURLWithPath: "/base")
        #expect(PathFormat.posix.string(for: url, relativeTo: base) == "/base/dir/it's a file.tar.gz")
        #expect(PathFormat.shellEscaped.string(for: url, relativeTo: base) == #"'/base/dir/it'\''s a file.tar.gz'"#)
        #expect(PathFormat.relative.string(for: url, relativeTo: base) == "dir/it's a file.tar.gz")
        #expect(PathFormat.name.string(for: url, relativeTo: base) == "it's a file.tar.gz")
        #expect(PathFormat.nameWithoutExtension.string(for: url, relativeTo: base) == "it's a file.tar")
        #expect(PathFormat.parent.string(for: url, relativeTo: base) == "/base/dir")
        #expect(PathFormat.fileURL.string(for: url, relativeTo: base) == "file:///base/dir/it's%20a%20file.tar.gz")
    }
}

@Suite(.serialized) @MainActor
struct MetadataTests {
    @Test func checksumsMatchKnownVectors() async throws {
        let root = try makeFixture()
        defer { try? FileManager.default.removeItem(at: root) }
        let file = root.appendingPathComponent("abc.txt")
        try Data("abc".utf8).write(to: file)
        #expect(try await FileChecksum.compute(.md5, of: file) == "900150983cd24fb0d6963f7d28e17f72")
        #expect(try await FileChecksum.compute(.sha1, of: file) == "a9993e364706816aba3e25717850c26c9cd0d89d")
        #expect(try await FileChecksum.compute(.sha256, of: file)
                == "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad")
        #expect(try await FileChecksum.compute(.sha512, of: file).hasPrefix("ddaf35a193617abacc417349ae204131"))
        #expect(FileChecksum.matches("ABCDEF", expected: "  abcdef\n"))
        #expect(!FileChecksum.matches("abcdef", expected: "abcdee"))
        #expect(ChecksumAlgorithm.md5.isLegacy && ChecksumAlgorithm.sha1.isLegacy && !ChecksumAlgorithm.sha256.isLegacy)
    }

    @Test func detailsDescribeFilesLinksAndPermissions() async throws {
        let root = try makeFixture()
        defer { try? FileManager.default.removeItem(at: root) }
        let file = root.appendingPathComponent("note.txt")
        try Data("hello".utf8).write(to: file)
        try FileManager.default.setAttributes([.posixPermissions: 0o640], ofItemAtPath: file.path)
        let link = root.appendingPathComponent("link")
        try FileManager.default.createSymbolicLink(atPath: link.path, withDestinationPath: "note.txt")

        let details = try await FileDetails.load(file)
        #expect(details.name == "note.txt")
        #expect(details.size == 5)
        #expect(!details.isDirectory && !details.isSymbolicLink)
        #expect(details.typeIdentifier == "public.plain-text")
        #expect(details.permissionsDescription == "rw-r----- (640)")
        #expect(details.owner == NSUserName())
        #expect(details.isReadable && details.isWritable && !details.isExecutable)

        let linkDetails = try await FileDetails.load(link)
        #expect(linkDetails.isSymbolicLink)
        #expect(linkDetails.linkDestination == "note.txt")

        await #expect(throws: (any Error).self) { try await FileDetails.load(root.appendingPathComponent("missing")) }
    }

    @Test func folderStatisticsCountRecursively() async throws {
        let root = try makeFixture()
        defer { try? FileManager.default.removeItem(at: root) }
        let sub = root.appendingPathComponent("sub")
        try FileManager.default.createDirectory(at: sub, withIntermediateDirectories: false)
        try Data(count: 100).write(to: root.appendingPathComponent("a.bin"))
        try Data(count: 50).write(to: sub.appendingPathComponent("b.bin"))
        try Data(count: 7).write(to: sub.appendingPathComponent(".hidden"))
        let statistics = try #require(await FolderStatistics.compute(for: root))
        #expect(statistics.fileCount == 3)
        #expect(statistics.folderCount == 1)
        #expect(statistics.hiddenCount == 1)
        #expect(statistics.totalSize == 157)
    }
}

@Suite(.serialized) @MainActor
struct FileActionTests {
    private func settle(_ model: FileExplorerModel, until done: () -> Bool) async throws {
        for _ in 0..<300 where !done() { try await Task.sleep(for: .milliseconds(20)) }
    }

    @Test func duplicateCopiesBesideTheOriginalWithoutOverwriting() async throws {
        let root = try makeFixture()
        defer { try? FileManager.default.removeItem(at: root) }
        try Data("one".utf8).write(to: root.appendingPathComponent("a.txt"))
        let model = FileExplorerModel(startPath: root.path)
        await model.refresh()
        model.duplicate(model.items)
        try await settle(model) { !model.isTransferring }
        #expect(model.operationError == nil)
        #expect(Set(model.items.map(\.name)) == ["a.txt", "a 1.txt"])
        #expect(try String(contentsOf: root.appendingPathComponent("a 1.txt"), encoding: .utf8) == "one")
    }

    @Test func extractingAnArchiveCreatesANewFolderAndNeverOverwrites() async throws {
        let root = try makeFixture()
        defer { try? FileManager.default.removeItem(at: root) }
        let folder = root.appendingPathComponent("data")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false)
        try Data("payload".utf8).write(to: folder.appendingPathComponent("inner.txt"))
        try await ArchiveBuilder.createZip(of: ["./data"], in: root, at: root.appendingPathComponent("data.zip"))

        // "data" already exists, so extraction must choose another name.
        let extracted = try await ArchiveBuilder.extractZip(root.appendingPathComponent("data.zip"))
        #expect(extracted.lastPathComponent == "data 1")
        #expect(try String(contentsOf: extracted.appendingPathComponent("data/inner.txt"), encoding: .utf8) == "payload")
        #expect(try String(contentsOf: folder.appendingPathComponent("inner.txt"), encoding: .utf8) == "payload")

        let bogus = root.appendingPathComponent("bogus.zip")
        try Data("not a zip".utf8).write(to: bogus)
        await #expect(throws: (any Error).self) { try await ArchiveBuilder.extractZip(bogus) }
        // A failed extraction leaves nothing behind, including its staging folder.
        let names = try FileManager.default.contentsOfDirectory(atPath: root.path)
        #expect(Set(names) == ["data", "data.zip", "data 1", "bogus.zip"])
    }

    @Test func templatesCreateFilesWithTheirContents() async throws {
        let root = try makeFixture()
        let templates = try makeFixture()
        defer {
            try? FileManager.default.removeItem(at: root)
            try? FileManager.default.removeItem(at: templates)
        }
        try Data("custom body".utf8).write(to: templates.appendingPathComponent("Letter.txt"))
        try FileManager.default.createDirectory(at: templates.appendingPathComponent("folder"), withIntermediateDirectories: false)
        let store = FileTemplateStore(directory: templates)
        store.reload()
        #expect(store.userTemplates.map(\.name) == ["Letter"])
        #expect(Set(FileTemplateStore.builtIn.map(\.id)).count == FileTemplateStore.builtIn.count)

        let model = FileExplorerModel(startPath: root.path)
        await model.refresh()
        let swift = try #require(FileTemplateStore.builtIn.first { $0.fileName == "Untitled.swift" })
        model.createFile(named: swift.fileName, contents: try swift.contents())
        model.createFile(named: "Letter.txt", contents: try store.userTemplates[0].contents())
        model.createFile(named: "Letter.txt", contents: try store.userTemplates[0].contents())
        #expect(try String(contentsOf: root.appendingPathComponent("Untitled.swift"), encoding: .utf8) == "import Foundation\n")
        #expect(try String(contentsOf: root.appendingPathComponent("Letter.txt"), encoding: .utf8) == "custom body")
        #expect(FileManager.default.fileExists(atPath: root.appendingPathComponent("Letter 2.txt").path))
    }

    @Test func favoritesPersistAndReorder() {
        let (defaults, suite) = makeDefaults()
        defer { defaults.removePersistentDomain(forName: suite) }
        let favorites = FavoriteFolders(defaults: defaults)
        for path in ["/a", "/b", "/c", "/a"] { favorites.add(path) }
        #expect(favorites.paths == ["/a", "/b", "/c"])
        favorites.move(fromOffsets: [0], toOffset: 3)
        #expect(favorites.paths == ["/b", "/c", "/a"])
        favorites.remove("/c")
        #expect(FavoriteFolders(defaults: defaults).paths == ["/b", "/a"])
    }

    @Test func closedTabsCanBeReopenedMostRecentFirst() {
        let (defaults, suite) = makeDefaults()
        defer { defaults.removePersistentDomain(forName: suite) }
        let services = AppServices(defaults: defaults)
        let first = BrowserSession(services: services)
        let second = BrowserSession(services: services)
        services.router.register(first)
        services.router.register(second)
        _ = first.model.navigate(to: "/usr")
        _ = second.model.navigate(to: "/tmp")
        #expect(!first.canReopenClosedTab)
        services.router.unregister(first)
        services.router.unregister(second)
        #expect(services.router.popRecentlyClosed() == "/tmp")
        #expect(services.router.popRecentlyClosed() == "/usr")
        #expect(services.router.popRecentlyClosed() == nil)
    }
}
