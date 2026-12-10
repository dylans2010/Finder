import AppKit
import Foundation
import Testing
@testable import Win_Finder

@Suite @MainActor
struct SearchPatternTests {
    @Test(arguments: [
        (".pdf", "report.PDF", true), (".pdf", "report.txt", false),
        (".", "has.ext", true), (".", "noext", false),
        ("doc*", "Document.txt", true), ("doc*", "my doc", false),
        ("*.t?t", "a.txt", true), ("*.t?t", "a.text", false),
        ("PORT", "report.txt", true), ("zzz", "report.txt", false),
    ])
    func matches(query: String, name: String, expected: Bool) throws {
        #expect(try #require(SearchPattern(query)).matches(name) == expected)
    }

    @Test func blankQueryHasNoPattern() {
        #expect(SearchPattern("   ") == nil)
    }
}

@Suite @MainActor
struct FileSystemHelperTests {
    @Test func nameCollisionAppendsSuffixBeforeExtension() throws {
        let root = try makeFixture()
        defer { try? FileManager.default.removeItem(at: root) }
        try Data().write(to: root.appendingPathComponent("a.txt"))
        try Data().write(to: root.appendingPathComponent("a 1.txt"))
        #expect(NameCollision.availableURL(forName: "a.txt", in: root).lastPathComponent == "a 2.txt")
        #expect(NameCollision.availableURL(forName: "b.txt", in: root).lastPathComponent == "b.txt")
    }

    @Test func nameCollisionSeesDanglingSymlinks() throws {
        let root = try makeFixture()
        defer { try? FileManager.default.removeItem(at: root) }
        try FileManager.default.createSymbolicLink(at: root.appendingPathComponent("link"),
                                                   withDestinationURL: root.appendingPathComponent("missing"))
        #expect(NameCollision.availableURL(forName: "link", in: root).lastPathComponent == "link 1")
    }

    @Test func historySkipsFoldersThatNoLongerExist() {
        var history = NavigationHistory()
        history.recordVisit(leaving: "/a")
        history.recordVisit(leaving: "/gone")
        #expect(history.goBack(from: "/c", isValid: { $0 != "/gone" }) == "/a")
        #expect(history.goForward(from: "/a", isValid: { _ in true }) == "/c")
        #expect(!history.canGoForward)
    }

    @Test func fileNameValidation() {
        for bad in ["", ".", "..", "a/b"] {
            #expect(throws: FileOperationError.invalidName(bad)) { try FileOperationError.validate(fileName: bad) }
        }
        #expect(throws: Never.self) { try FileOperationError.validate(fileName: "ok name.txt") }
    }

    @Test func recentsAreCappedDeduplicatedAndValidatedOnLoad() {
        let (defaults, suite) = makeDefaults()
        defer { defaults.removePersistentDomain(forName: suite) }
        defaults.set(["relative/path", "/kept"], forKey: PreferenceKey.recentPaths)
        let recents = RecentLocations(defaults: defaults)
        #expect(recents.paths == ["/kept"])
        for index in 0..<15 { recents.record("/p\(index)") }
        recents.record("/p3")
        #expect(recents.paths.count == RecentLocations.limit)
        #expect(recents.paths.first == "/p3")
        #expect(recents.paths.filter { $0 == "/p3" }.count == 1)
        #expect(RecentLocations(defaults: defaults).paths == recents.paths)
    }
}

@Suite(.serialized) @MainActor
struct BrowserModelTests {
    @Test func newFolderIsSelectedOnceListed() async throws {
        let root = try makeFixture()
        defer { try? FileManager.default.removeItem(at: root) }
        let model = FileExplorerModel(startPath: root.path)
        await model.refresh()
        model.createFolder(named: "Made")
        await model.refresh()
        #expect(model.operationError == nil)
        #expect(model.selectedItems.map(\.name) == ["Made"])
        #expect(model.revealRequest != nil)
    }

    @Test func invalidNamesAreReportedAndCreateNothing() async throws {
        let root = try makeFixture()
        defer { try? FileManager.default.removeItem(at: root) }
        let model = FileExplorerModel(startPath: root.path)
        await model.refresh()
        model.createFile(named: "a/b")
        #expect(model.operationError != nil)
        #expect(try FileManager.default.contentsOfDirectory(atPath: root.path).isEmpty)
    }

    @Test func unreadableFolderReportsLoadError() async throws {
        let root = try makeFixture()
        defer {
            try? FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: root.path)
            try? FileManager.default.removeItem(at: root)
        }
        try FileManager.default.setAttributes([.posixPermissions: 0o000], ofItemAtPath: root.path)
        let model = FileExplorerModel(startPath: root.path)
        await model.refresh()
        #expect(model.loadFailure == .permissionDenied)
        #expect(model.displayed.isEmpty)
    }

    @Test func vanishedFolderFallsBackToNearestAncestor() async throws {
        let root = try makeFixture()
        defer { try? FileManager.default.removeItem(at: root) }
        let child = root.appendingPathComponent("child")
        try FileManager.default.createDirectory(at: child, withIntermediateDirectories: false)
        let model = FileExplorerModel(startPath: child.path)
        await model.refresh()
        try FileManager.default.removeItem(at: child)
        await model.refresh()
        #expect(model.currentPath == root.path)
    }

    @Test func trashAndPermanentDeleteRunInBackgroundAndRefresh() async throws {
        let root = try makeFixture()
        defer { try? FileManager.default.removeItem(at: root) }
        try Data("x".utf8).write(to: root.appendingPathComponent("gone.txt"))
        let model = FileExplorerModel(startPath: root.path)
        await model.refresh()
        model.deletePermanently(model.items)
        for _ in 0..<200 where FileManager.default.fileExists(atPath: root.appendingPathComponent("gone.txt").path) {
            try await Task.sleep(for: .milliseconds(10))
        }
        #expect(try FileManager.default.contentsOfDirectory(atPath: root.path).isEmpty)
    }

    @Test func contextMenuReflectsSelection() async throws {
        let root = try makeFixture()
        defer { try? FileManager.default.removeItem(at: root) }
        try Data("x".utf8).write(to: root.appendingPathComponent("a.txt"))
        let (defaults, suite) = makeDefaults()
        defer { defaults.removePersistentDomain(forName: suite) }
        let session = BrowserSession(services: AppServices(defaults: defaults))
        _ = session.model.navigate(to: root.path)
        await session.model.refresh()
        let menu = NSMenu()

        session.model.selection = Set(session.model.displayed.map(\.url))
        FileContextMenu.populate(menu, session: session)
        var titles = menu.items.filter { !$0.isSeparatorItem }.map(\.title)
        for expected in ["Open", "Quick Look", "Copy", "Cut", "Paste", "Duplicate", "Copy as Path", "Rename",
                         "Compress to ZIP", "AirDrop", "Get Info", "Move to Trash", "Delete Permanently…"] {
            #expect(titles.contains(expected), "missing \(expected)")
        }
        // Folder-only and archive-only actions are absent for a text file.
        #expect(!titles.contains("Open in New Tab"))
        #expect(!titles.contains("Extract Archive"))
        #expect(menu.items.first { $0.title == "Delete Permanently…" }?.isAlternate == true)
        #expect(menu.items.first { $0.title == "Copy as Path" }?.submenu?.items.count == PathFormat.allCases.count)

        session.model.selection = []
        FileContextMenu.populate(menu, session: session)
        titles = menu.items.filter { !$0.isSeparatorItem }.map(\.title)
        for expected in ["New Folder", "New File", "New File from Template", "Paste", "Select All", "Refresh",
                         "Sort By", "Show Hidden Files", "Open in Terminal"] {
            #expect(titles.contains(expected), "missing \(expected)")
        }
        #expect(!titles.contains("Move to Trash"))
    }
}

@Suite(.serialized) @MainActor
struct ExtensionTests {
    private func write(_ json: String, named name: String, in directory: URL) throws {
        let folder = directory.appendingPathComponent(name)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try Data(json.utf8).write(to: folder.appendingPathComponent("action.json"))
    }

    @Test func discoveredExtensionIsNotRunnableUntilTrusted() throws {
        let root = try makeFixture()
        let (defaults, suite) = makeDefaults()
        defer {
            try? FileManager.default.removeItem(at: root)
            defaults.removePersistentDomain(forName: suite)
        }
        try write(#"{"name":"Tool","extensions":["*"],"command":"true {file}"}"#, named: "tool", in: root)
        let store = ExtensionStore(directory: root, defaults: defaults)
        store.reload()
        var entry = try #require(store.entries.first)
        #expect(!entry.isTrusted)
        #expect(store.actions.isEmpty)

        store.trust(entry)
        #expect(store.actions.map(\.name) == ["Tool"])

        // Disabling and re-enabling renames the folder but keeps the approval.
        entry = try #require(store.entries.first)
        try store.setEnabled(false, for: entry)
        #expect(store.actions.isEmpty)
        try store.setEnabled(true, for: try #require(store.entries.first))
        #expect(store.actions.count == 1)

        // Any change to the manifest requires approval again.
        try write(#"{"name":"Tool","extensions":["*"],"command":"rm -rf {file}"}"#, named: "tool", in: root)
        store.reload()
        #expect(store.actions.isEmpty)
        #expect(store.entries.first?.isTrusted == false)
    }

    @Test func extensionsAuthoredInAppAreTrustedAndRoundTrip() throws {
        let root = try makeFixture()
        let (defaults, suite) = makeDefaults()
        defer {
            try? FileManager.default.removeItem(at: root)
            defaults.removePersistentDomain(forName: suite)
        }
        let store = ExtensionStore(directory: root, defaults: defaults)
        let manifest = ExtensionManifest(
            name: "My Git", extensions: ["*"], context: ["folder"],
            submenu: [.init(name: "Pull", command: "git pull"), .init(separator: true),
                      .init(name: "More", submenu: [.init(name: "Push", command: "git push")])])
        try store.create(manifest, iconURL: nil)
        let entry = try #require(store.entries.first)
        #expect(entry.url.lastPathComponent == "my-git")
        #expect(entry.isTrusted)
        #expect(entry.manifest == manifest)
        #expect(entry.manifest?.allCommands == ["git pull", "git push"])
        let action = try #require(store.actions.first)
        #expect(action.matches(ext: "", context: .folder))
        #expect(!action.matches(ext: "txt", context: .file))

        var renamed = manifest
        renamed.name = "Other"
        try store.update(entry, with: renamed, iconURL: nil)
        #expect(store.entries.map(\.url.lastPathComponent) == ["other"])
        #expect(store.actions.map(\.name) == ["Other"])
    }

    @Test func invalidManifestIsListedWithProblemAndNeverLoaded() throws {
        let root = try makeFixture()
        let (defaults, suite) = makeDefaults()
        defer {
            try? FileManager.default.removeItem(at: root)
            defaults.removePersistentDomain(forName: suite)
        }
        try write("{ not json", named: "broken", in: root)
        try write(#"{"name":"NoAction","extensions":["*"]}"#, named: "empty", in: root)
        let store = ExtensionStore(directory: root, defaults: defaults)
        store.reload()
        #expect(store.entries.count == 2)
        #expect(store.entries.allSatisfy { $0.problem != nil && $0.manifest == nil })
        #expect(store.actions.isEmpty)
    }

    @Test(arguments: ["plain.txt", "sp ace.txt", "$(touch injected).txt", "quo'te\".txt", "; touch injected #.txt"])
    func runnerPassesFilePathsAsLiteralArguments(_ filename: String) async throws {
        let root = try makeFixture()
        defer { try? FileManager.default.removeItem(at: root) }
        let file = root.appendingPathComponent(filename)
        try Data("x".utf8).write(to: file)
        for command in ["cp {file} {file}.copy", "cp '{file}' \"{file}\".copy2"] {
            try await ExtensionRunner.run(command, path: file.path)
        }
        let names = Set(try FileManager.default.contentsOfDirectory(atPath: root.path))
        #expect(names == [filename, filename + ".copy", filename + ".copy2"])
    }

    @Test func runnerReportsFailureWithStderr() async throws {
        await #expect {
            try await ExtensionRunner.run("echo boom >&2; exit 3", path: "/")
        } throws: { error in
            guard let failure = error as? ExtensionRunner.Failure else { return false }
            return failure.status == 3 && failure.output == "boom"
        }
    }
}

@Suite(.serialized) @MainActor
struct PermissionTests {
    @Test func failuresAreClassifiedByUnderlyingCause() {
        func cocoa(_ code: Int, posix: Int32) -> NSError {
            NSError(domain: NSCocoaErrorDomain, code: code,
                    userInfo: [NSUnderlyingErrorKey: NSError(domain: NSPOSIXErrorDomain, code: Int(posix))])
        }
        // The privacy system answers EPERM; file permissions answer EACCES.
        #expect(FolderLoadFailure(error: cocoa(NSFileReadNoPermissionError, posix: EPERM)) == .privacyDenied)
        #expect(FolderLoadFailure(error: cocoa(NSFileReadNoPermissionError, posix: EACCES)) == .permissionDenied)
        #expect(FolderLoadFailure(error: cocoa(NSFileReadNoSuchFileError, posix: ENOENT)) == .notFound)
        #expect(FolderLoadFailure(error: NSError(domain: NSPOSIXErrorDomain, code: Int(EIO))) == .volumeUnavailable)
        #expect(FolderLoadFailure(error: NSError(domain: NSCocoaErrorDomain, code: NSFileReadNoPermissionError)) == .permissionDenied)
        if case .other = FolderLoadFailure(error: NSError(domain: "x", code: 1)) {} else { Issue.record("expected .other") }
    }

    @Test func hiddenFilesAreListedAndSearchedOnlyWhenEnabled() async throws {
        let root = try makeFixture()
        defer { try? FileManager.default.removeItem(at: root) }
        try Data().write(to: root.appendingPathComponent(".secret.txt"))
        try Data().write(to: root.appendingPathComponent("plain.txt"))
        let model = FileExplorerModel(startPath: root.path)
        await model.refresh()
        #expect(model.displayed.map(\.name) == ["plain.txt"])
        model.showsHiddenFiles = true
        await model.refresh()
        #expect(model.displayed.map(\.name) == [".secret.txt", "plain.txt"])
        model.searchText = ".txt"
        for _ in 0..<200 where model.isSearching { try await Task.sleep(for: .milliseconds(20)) }
        #expect(model.displayed.count == 2)
    }

    @Test func browsingUpdatesProtectedFolderStatusWithoutProbing() throws {
        let (defaults, suite) = makeDefaults()
        defer { defaults.removePersistentDomain(forName: suite) }
        let store = PermissionsStore(defaults: defaults)
        let folder = try #require(ProtectedFolder.all.first)
        let path = try #require(folder.url?.path)
        #expect(store.status(of: folder) == .notRequested)
        store.noteAccess(to: path, failure: .privacyDenied)
        #expect(store.status(of: folder) == .denied)
        store.noteAccess(to: path, failure: nil)
        #expect(store.status(of: folder) == .granted)
        store.noteAccess(to: "/somewhere/else", failure: .privacyDenied)
        #expect(store.status(of: folder) == .granted)
    }

    @Test func unresolvableFolderAuthorizationsAreDroppedOnRestore() throws {
        let root = try makeFixture()
        let (defaults, suite) = makeDefaults()
        defer {
            try? FileManager.default.removeItem(at: root)
            defaults.removePersistentDomain(forName: suite)
        }
        let valid = try root.bookmarkData()
        defaults.set([root.path: valid, "/gone": Data("not a bookmark".utf8)], forKey: PreferenceKey.folderBookmarks)
        let store = FolderAccessStore(defaults: defaults)
        store.restore()
        #expect(store.authorizedPaths == [root.path])
        store.revoke(root.path)
        #expect(store.authorizedPaths.isEmpty)
        #expect((defaults.dictionary(forKey: PreferenceKey.folderBookmarks) ?? [:]).isEmpty)
    }
}
