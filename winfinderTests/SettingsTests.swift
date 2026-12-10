import AppKit
import Foundation
import Testing
@testable import Win_Finder

@Suite @MainActor
struct SettingsTests {
    // MARK: Startup location

    @Test func startupLocationDefaultsToHome() {
        let (defaults, _) = makeDefaults()
        #expect(StartupLocation.resolvedPath(defaults: defaults) == FileManager.default.homeDirectoryForCurrentUser.path)
    }

    @Test func startupLocationResolvesStandardFolders() throws {
        let (defaults, _) = makeDefaults()
        defaults.set(StartupLocation.downloads.rawValue, forKey: PreferenceKey.settingsStartupLocation)
        let downloads = try #require(FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask).first?.path)
        let expected = DirectoryLister.isDirectory(atPath: downloads) ? downloads : FileManager.default.homeDirectoryForCurrentUser.path
        #expect(StartupLocation.resolvedPath(defaults: defaults) == expected)
    }

    @Test func customStartupFolderFallsBackToHomeWhenMissing() throws {
        let root = try makeFixture()
        defer { try? FileManager.default.removeItem(at: root) }
        let (defaults, _) = makeDefaults()
        defaults.set(StartupLocation.custom.rawValue, forKey: PreferenceKey.settingsStartupLocation)
        defaults.set(root.path, forKey: PreferenceKey.settingsStartupCustomPath)
        #expect(StartupLocation.resolvedPath(defaults: defaults) == root.path)
        defaults.set(root.appendingPathComponent("missing").path, forKey: PreferenceKey.settingsStartupCustomPath)
        #expect(StartupLocation.resolvedPath(defaults: defaults) == FileManager.default.homeDirectoryForCurrentUser.path)
        defaults.set("relative/path", forKey: PreferenceKey.settingsStartupCustomPath)
        #expect(StartupLocation.resolvedPath(defaults: defaults) == FileManager.default.homeDirectoryForCurrentUser.path)
    }

    @Test func lastVisitedUsesMostRecentExistingFolder() throws {
        let root = try makeFixture()
        defer { try? FileManager.default.removeItem(at: root) }
        let (defaults, _) = makeDefaults()
        defaults.set(StartupLocation.lastVisited.rawValue, forKey: PreferenceKey.settingsStartupLocation)
        let recents = RecentLocations(defaults: defaults)
        recents.record(root.path)
        recents.record(root.appendingPathComponent("gone").path)
        #expect(StartupLocation.resolvedPath(defaults: defaults) == root.path)
    }

    @Test func newTabPathFollowsSetting() throws {
        let root = try makeFixture()
        defer { try? FileManager.default.removeItem(at: root) }
        let (defaults, _) = makeDefaults()
        let session = BrowserSession(services: AppServices(defaults: defaults))
        _ = session.model.navigate(to: root.path)
        #expect(session.defaultNewTabPath == root.path)
        defaults.set(NewTabLocation.startupLocation.rawValue, forKey: PreferenceKey.settingsNewTabLocation)
        #expect(session.defaultNewTabPath == FileManager.default.homeDirectoryForCurrentUser.path)
    }

    @Test func openingAFolderInTheSameWindowNavigates() async throws {
        let root = try makeFixture()
        defer { try? FileManager.default.removeItem(at: root) }
        let child = root.appendingPathComponent("child")
        try FileManager.default.createDirectory(at: child, withIntermediateDirectories: false)
        let (defaults, _) = makeDefaults()
        #expect(FolderOpenBehavior.current(defaults) == .sameWindow)
        let session = BrowserSession(services: AppServices(defaults: defaults))
        _ = session.model.navigate(to: root.path)
        await session.model.refresh()
        let item = try #require(session.model.items.first)
        session.open([item])
        #expect(session.model.currentURL.resolvingSymlinksInPath().path == child.resolvingSymlinksInPath().path)
        defaults.set(FolderOpenBehavior.newWindow.rawValue, forKey: PreferenceKey.settingsOpenFoldersIn)
        #expect(FolderOpenBehavior.current(defaults) == .newWindow)
    }

    @Test func trashConfirmationAndEditorFollowSettings() throws {
        let root = try makeFixture()
        defer { try? FileManager.default.removeItem(at: root) }
        let (defaults, _) = makeDefaults()
        let session = BrowserSession(services: AppServices(defaults: defaults))
        #expect(!session.confirmsTrash)
        defaults.set(true, forKey: PreferenceKey.settingsConfirmTrash)
        #expect(session.confirmsTrash)

        let command = try #require(CommandRegistry.command("tools.openInEditor"))
        #expect(session.preferredEditorURL == nil)
        defaults.set(root.appendingPathComponent("Missing.app").path, forKey: PreferenceKey.settingsPreferredEditor)
        #expect(session.preferredEditorURL == nil)
        let editor = root.appendingPathComponent("Editor.app")
        try FileManager.default.createDirectory(at: editor, withIntermediateDirectories: false)
        defaults.set(editor.path, forKey: PreferenceKey.settingsPreferredEditor)
        #expect(session.preferredEditorURL?.path == editor.path)
        // Still disabled with nothing selected.
        #expect(!command.isEnabled(session))
    }

    // MARK: Search

    @Test func searchPreferencesReadDefaultsAndRejectUnknownLimits() {
        let (defaults, _) = makeDefaults()
        #expect(SearchPreferences(defaults: defaults) == SearchPreferences())
        #expect(SearchPreferences(defaults: defaults).includesPackageContents)
        defaults.set(1000, forKey: PreferenceKey.settingsSearchResultLimit)
        defaults.set(true, forKey: PreferenceKey.settingsSearchIncludesHidden)
        defaults.set(false, forKey: PreferenceKey.settingsSearchPackageContents)
        let options = SearchPreferences(defaults: defaults)
        #expect(options.resultLimit == 1000)
        #expect(options.includesHidden)
        #expect(!options.includesPackageContents)
        defaults.set(7, forKey: PreferenceKey.settingsSearchResultLimit)
        #expect(SearchPreferences(defaults: defaults).resultLimit == FileSearch.resultLimit)
    }

    @Test func searchHonoursLimit() async throws {
        let root = try makeFixture()
        defer { try? FileManager.default.removeItem(at: root) }
        for index in 0..<5 { try Data().write(to: root.appendingPathComponent("match\(index).txt")) }
        let limited = try #require(await FileSearch.run(query: "match", in: root, limit: 3))
        #expect(limited.items.count == 3)
        #expect(limited.isTruncated)
        let all = try #require(await FileSearch.run(query: "match", in: root, limit: 100))
        #expect(all.items.count == 5)
        #expect(!all.isTruncated)
    }

    @Test func searchHiddenAndPackageOptions() async throws {
        let root = try makeFixture()
        defer { try? FileManager.default.removeItem(at: root) }
        try Data().write(to: root.appendingPathComponent(".match-hidden"))
        let package = root.appendingPathComponent("Thing.app/Contents", isDirectory: true)
        try FileManager.default.createDirectory(at: package, withIntermediateDirectories: true)
        try Data().write(to: package.appendingPathComponent("match-inside.txt"))

        func names(hidden: Bool, packages: Bool) async throws -> Set<String> {
            let outcome = try #require(await FileSearch.run(query: "match", in: root, includingHidden: hidden,
                                                            includingPackageContents: packages))
            return Set(outcome.items.map(\.name))
        }
        #expect(try await names(hidden: false, packages: true) == ["match-inside.txt"])
        #expect(try await names(hidden: true, packages: true) == [".match-hidden", "match-inside.txt"])
        #expect(try await names(hidden: true, packages: false) == [".match-hidden"])
    }

    @Test func modelSearchUsesSearchPreferences() async throws {
        let root = try makeFixture()
        defer { try? FileManager.default.removeItem(at: root) }
        try Data().write(to: root.appendingPathComponent(".match-hidden"))
        try Data().write(to: root.appendingPathComponent("match-visible"))
        let (defaults, _) = makeDefaults()
        defaults.set(true, forKey: PreferenceKey.settingsSearchIncludesHidden)
        let model = FileExplorerModel(startPath: root.path, preferences: defaults)
        await model.refresh()
        #expect(model.displayed.map(\.name) == ["match-visible"])
        model.searchText = "match"
        try await Task.sleep(for: .milliseconds(50))
        for _ in 0..<300 where model.isSearching { try await Task.sleep(for: .milliseconds(20)) }
        #expect(Set(model.displayed.map(\.name)) == [".match-hidden", "match-visible"])
    }

    // MARK: Preference keys and reset

    @Test func allKeysCoversEveryPreferenceKeyConstant() throws {
        let source = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("winfinder/Core/Persistence/PreferenceKey.swift")
        let text = try String(contentsOf: source, encoding: .utf8)
        // Only the top level: the nested Scene keys belong to scene storage.
        let topLevel = text.components(separatedBy: "enum Scene").first ?? text
        let regex = try NSRegularExpression(pattern: #"static let \w+ = "([^"]+)""#)
        let values = regex.matches(in: topLevel, range: NSRange(topLevel.startIndex..., in: topLevel)).compactMap {
            Range($0.range(at: 1), in: topLevel).map { String(topLevel[$0]) }
        }
        #expect(!values.isEmpty)
        #expect(Set(values) == Set(PreferenceKey.allKeys), "PreferenceKey.allKeys is out of date")
        #expect(Set(PreferenceKey.allKeys).count == PreferenceKey.allKeys.count)
    }

    @Test func resetKeepsUserDataAndTrustUnlessAsked() {
        let (defaults, _) = makeDefaults()
        for key in PreferenceKey.allKeys { defaults.set("value", forKey: key) }
        SettingsReset.reset(defaults, includingTrust: false)
        #expect(defaults.object(forKey: PreferenceKey.favoriteFolders) != nil)
        #expect(defaults.object(forKey: PreferenceKey.trustedExtensions) != nil)
        #expect(defaults.object(forKey: PreferenceKey.folderBookmarks) != nil)
        #expect(defaults.object(forKey: PreferenceKey.showHiddenFiles) == nil)
        #expect(defaults.object(forKey: PreferenceKey.settingsStartupLocation) == nil)
        let remaining = PreferenceKey.allKeys.filter { defaults.object(forKey: $0) != nil }
        #expect(Set(remaining) == SettingsReset.preservedKeys.union(SettingsReset.trustKeys))

        SettingsReset.reset(defaults, includingTrust: true)
        #expect(defaults.object(forKey: PreferenceKey.trustedExtensions) == nil)
        #expect(defaults.object(forKey: PreferenceKey.folderBookmarks) == nil)
        #expect(defaults.object(forKey: PreferenceKey.favoriteFolders) != nil)
    }

    // MARK: Diagnostics and storage

    @Test func diagnosticsContainNoPaths() throws {
        let (defaults, _) = makeDefaults()
        defaults.set("/Users/someone/Secret Project", forKey: PreferenceKey.settingsStartupCustomPath)
        defaults.set(["/Users/someone/a", "/Users/someone/b"], forKey: PreferenceKey.recentPaths)
        defaults.set(["/Users/someone/ext.json": "abc"], forKey: PreferenceKey.trustedExtensions)
        defaults.set("/Applications/Editor.app", forKey: PreferenceKey.settingsPreferredEditor)
        defaults.set(true, forKey: PreferenceKey.showHiddenFiles)
        defaults.set(500, forKey: PreferenceKey.settingsSearchResultLimit)
        defaults.set("list", forKey: PreferenceKey.defaultViewMode)
        let report = DiagnosticsReport(
            appVersion: "1.0 (1)", systemVersion: "Version 27.0",
            fullDiskAccess: .granted, folderPermissions: [.init(name: "Desktop", status: .denied)],
            extensionCount: 3, enabledExtensionCount: 2, approvedExtensionCount: 1,
            settings: DiagnosticsReport.settingsSnapshot(defaults))
        let text = report.text
        #expect(!text.contains("/Users"))
        #expect(!text.contains("Secret"))
        #expect(!text.contains("/Applications"))
        #expect(text.contains("App version: 1.0 (1)"))
        #expect(text.contains("Full Disk Access: granted"))
        #expect(text.contains("Desktop: denied"))
        #expect(text.contains("Installed: 3"))
        #expect(text.contains("\(PreferenceKey.showHiddenFiles) = on"))
        #expect(text.contains("\(PreferenceKey.settingsSearchResultLimit) = 500"))
        #expect(text.contains("\(PreferenceKey.defaultViewMode) = list"))
        #expect(text.contains("\(PreferenceKey.recentPaths) = 2 item(s)"))
        #expect(text.contains("\(PreferenceKey.settingsStartupCustomPath) = set"))
    }

    @Test func diagnosticsAreWrittenToTheChosenFile() async throws {
        let root = try makeFixture()
        defer { try? FileManager.default.removeItem(at: root) }
        let url = root.appendingPathComponent("diag.txt")
        try await DiagnosticsReport.write("hello\n", to: url)
        #expect(try String(contentsOf: url, encoding: .utf8) == "hello\n")
    }

    @Test func storageUsageMeasuresTopLevelItems() async throws {
        let root = try makeFixture()
        defer { try? FileManager.default.removeItem(at: root) }
        try Data(count: 100).write(to: root.appendingPathComponent("SmartFolders.json"))
        let templates = root.appendingPathComponent("Templates/Nested", isDirectory: true)
        try FileManager.default.createDirectory(at: templates, withIntermediateDirectories: true)
        try Data(count: 30).write(to: templates.appendingPathComponent("a.txt"))
        try Data(count: 20).write(to: root.appendingPathComponent("Templates/b.txt"))
        let usage = await AppStorageUsage.measure(root)
        #expect(usage.entries.map(\.name) == ["SmartFolders.json", "Templates"])
        #expect(usage.entries.map(\.size) == [100, 50])
        #expect(usage.entries.map(\.isDirectory) == [false, true])
        #expect(usage.totalSize == 150)
        #expect(await AppStorageUsage.measure(root.appendingPathComponent("missing")).entries.isEmpty)
    }

    @Test func clearingCachesEmptiesThumbnailCache() {
        ThumbnailCache.shared.removeAll()
        FileIconProvider.shared.removeAll()
        #expect(ThumbnailCache.shared.count == 0)
    }

    // MARK: Shortcuts

    @Test func shortcutCatalogListsEveryCommandWithoutConflicts() {
        let catalog = ShortcutCatalog.all
        for command in CommandRegistry.all {
            #expect(catalog.contains { $0.id == command.id && $0.keys == command.shortcutDescription })
        }
        #expect(ShortcutCatalog.conflicts().isEmpty, "\(ShortcutCatalog.conflicts().keys.sorted())")
    }

    @Test func shortcutConflictsAndFilteringWork() {
        let entries = [
            ShortcutCatalog.Entry(id: "a", title: "Alpha", category: "File", keys: "⌘K"),
            ShortcutCatalog.Entry(id: "b", title: "Beta", category: "Go", keys: "⌘K"),
            ShortcutCatalog.Entry(id: "c", title: "Gamma", category: "Go", keys: nil),
            ShortcutCatalog.Entry(id: "d", title: "Delta", category: "View", keys: nil),
        ]
        #expect(ShortcutCatalog.conflicts(in: entries).keys.sorted() == ["⌘K"])
        #expect(ShortcutCatalog.filter(entries, query: "go").map(\.id) == ["b", "c"])
        #expect(ShortcutCatalog.filter(entries, query: "⌘K").map(\.id) == ["a", "b"])
        #expect(ShortcutCatalog.filter(entries, query: "  ").count == 4)
    }
}
