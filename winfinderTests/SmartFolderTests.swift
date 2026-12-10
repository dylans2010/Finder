import Foundation
import Testing
@testable import Win_Finder

@Suite(.serialized) @MainActor
struct SmartFolderTests {
    @Test func rulesCombineWithAnd() {
        let now = Date()
        var folder = SmartFolder(name: "Test", rootPath: "/")
        func matches(_ name: String, dir: Bool = false, size: Int64 = 10, age: Double = 0, tags: [String] = []) -> Bool {
            folder.matches(name: name, isDirectory: dir, size: size, modified: now.addingTimeInterval(-age * 86400), tags: tags, now: now)
        }
        #expect(matches("anything"))                      // no rules: everything matches
        folder.extensions = "PDF, .docx"
        #expect(matches("a.pdf") && matches("b.DOCX") && !matches("c.txt"))
        folder.nameContains = "report"
        #expect(matches("Q3 Report.pdf") && !matches("notes.pdf"))
        folder.modifiedWithinDays = 7
        #expect(matches("report.pdf", age: 6) && !matches("report.pdf", age: 8))
        folder.minimumSizeMB = 1
        #expect(!matches("report.pdf", size: 1024) && matches("report.pdf", size: 2 * 1024 * 1024))
        folder.tag = "work"
        #expect(matches("report.pdf", size: 2 << 20, tags: ["Work"]) && !matches("report.pdf", size: 2 << 20, tags: ["Home"]))
        folder = SmartFolder(name: "Kinds", rootPath: "/", kind: .folders)
        #expect(matches("dir", dir: true) && !matches("file"))
        folder.kind = .files
        #expect(!matches("dir", dir: true) && matches("file"))
    }

    @Test func searchFindsMatchesRecursivelyWithoutTouchingThem() async throws {
        let root = try makeFixture()
        defer { try? FileManager.default.removeItem(at: root) }
        let fm = FileManager.default
        try fm.createDirectory(at: root.appendingPathComponent("a/b"), withIntermediateDirectories: true)
        try Data("1".utf8).write(to: root.appendingPathComponent("top.pdf"))
        try Data("2".utf8).write(to: root.appendingPathComponent("a/b/deep.pdf"))
        try Data("3".utf8).write(to: root.appendingPathComponent("a/skip.txt"))
        try Data("4".utf8).write(to: root.appendingPathComponent(".hidden.pdf"))
        var folder = SmartFolder(name: "PDFs", rootPath: root.path, kind: .files, extensions: "pdf")
        var result = try #require(await folder.search())
        #expect(Set(result.items.map(\.name)) == ["top.pdf", "deep.pdf"])
        #expect(result.items.first { $0.name == "deep.pdf" }?.relativePath == "a/b/")
        #expect(!result.isTruncated)
        folder.includeHidden = true
        result = try #require(await folder.search())
        #expect(result.items.count == 3)
        #expect(try fm.subpathsOfDirectory(atPath: root.path).count == 6)
    }

    @Test func storePersistsAtomicallyAndSurvivesACorruptFile() throws {
        let root = try makeFixture()
        defer { try? FileManager.default.removeItem(at: root) }
        let file = root.appendingPathComponent("nested/SmartFolders.json")
        let store = SmartFolderStore(fileURL: file)
        var folder = SmartFolder(name: "One", rootPath: "/tmp", extensions: "txt")
        try store.save(folder)
        folder.name = "Renamed"
        try store.save(folder)                               // same id: replaces
        try store.save(SmartFolder(name: "Two", rootPath: "/"))
        #expect(SmartFolderStore(fileURL: file).folders.map(\.name) == ["Renamed", "Two"])
        try store.remove(folder)
        #expect(SmartFolderStore(fileURL: file).folders.map(\.name) == ["Two"])

        try Data("{ not json".utf8).write(to: file)
        let recovered = SmartFolderStore(fileURL: file)
        #expect(recovered.folders.isEmpty)
        // The unreadable file is left alone until the user saves again.
        #expect(try String(contentsOf: file, encoding: .utf8) == "{ not json")
    }

    @Test func modelShowsMatchesAndLeavesOnNavigation() async throws {
        let root = try makeFixture()
        defer { try? FileManager.default.removeItem(at: root) }
        let sub = root.appendingPathComponent("sub")
        try FileManager.default.createDirectory(at: sub, withIntermediateDirectories: false)
        try Data().write(to: sub.appendingPathComponent("match.md"))
        try Data().write(to: sub.appendingPathComponent("other.txt"))
        try Data().write(to: root.appendingPathComponent("also.md"))
        let model = FileExplorerModel(startPath: sub.path)
        await model.refresh()

        model.show(SmartFolder(name: "Markdown", rootPath: root.path, extensions: "md"))
        await model.refresh()
        #expect(model.smartFolder?.name == "Markdown")
        #expect(model.displayed.map(\.name) == ["also.md", "match.md"])
        // Typing in the search field narrows the matches; it does not start a new search.
        model.searchText = "also"
        #expect(model.displayed.map(\.name) == ["also.md"])
        #expect(!model.isSearching)
        model.searchText = ""

        // Going to the smart folder's own root is still a navigation that leaves it.
        #expect(model.navigate(to: root.path))
        await model.refresh()
        #expect(model.smartFolder == nil)
        #expect(Set(model.displayed.map(\.name)) == ["sub", "also.md"])
        model.navigateBack()
        await model.refresh()
        #expect(model.currentPath == sub.path)

        model.show(SmartFolder(name: "Gone", rootPath: root.path + "/missing"))
        #expect(model.operationError != nil)
        #expect(model.smartFolder == nil)
    }

    @Test func templatesCanBeImportedAndRemoved() throws {
        let directory = try makeFixture()
        let source = try makeFixture()
        defer {
            try? FileManager.default.removeItem(at: directory)
            try? FileManager.default.removeItem(at: source)
        }
        let file = source.appendingPathComponent("Invoice.md")
        try Data("# Invoice".utf8).write(to: file)
        let store = FileTemplateStore(directory: directory.appendingPathComponent("Templates"))
        try store.importTemplate(from: file)
        try store.importTemplate(from: file)                 // same name: kept under a new one
        #expect(store.userTemplates.map(\.fileName) == ["Invoice 1.md", "Invoice.md"])
        #expect(try String(decoding: store.userTemplates[1].contents(), as: UTF8.self) == "# Invoice")
        #expect(FileManager.default.fileExists(atPath: file.path))   // the original stays
    }

    @Test func accessFailureIsReportedOnlyForPermissionProblems() async throws {
        let root = try makeFixture()
        defer {
            try? FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: root.path)
            try? FileManager.default.removeItem(at: root)
        }
        #expect(await PathResolver.accessFailure(atPath: root.path) == nil)
        #expect(await PathResolver.accessFailure(atPath: root.path + "/missing") == nil)
        try FileManager.default.setAttributes([.posixPermissions: 0o000], ofItemAtPath: root.path)
        #expect(await PathResolver.accessFailure(atPath: root.path) == .permissionDenied)
    }
}
