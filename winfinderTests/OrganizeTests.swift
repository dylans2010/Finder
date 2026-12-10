import Foundation
import Testing
@testable import Win_Finder

@Suite(.serialized) @MainActor
struct OrganizeTests {
    @Test func kindFoldersFollowTheFileType() {
        let expected = [
            "jpg": "Images", "PNG": "Images", "mov": "Videos", "mp3": "Audio", "pdf": "Documents", "txt": "Documents",
            "zip": "Archives", "dmg": "Installers", "swift": "Code", "xyzunknown": "Other", "": "Other",
        ]
        for (ext, folder) in expected {
            #expect(FolderOrganizer.kindFolder(forExtension: ext) == folder, "\(ext)")
        }
    }

    @Test func planLeavesFoldersAloneAndApplyNeverOverwrites() async throws {
        let root = try makeFixture()
        defer { try? FileManager.default.removeItem(at: root) }
        let fm = FileManager.default
        try fm.createDirectory(at: root.appendingPathComponent("Images"), withIntermediateDirectories: false)
        try Data("existing".utf8).write(to: root.appendingPathComponent("Images/photo.jpg"))
        try Data("new".utf8).write(to: root.appendingPathComponent("photo.jpg"))
        try Data("doc".utf8).write(to: root.appendingPathComponent("notes.txt"))
        try fm.createDirectory(at: root.appendingPathComponent("keep me"), withIntermediateDirectories: false)

        let model = FileExplorerModel(startPath: root.path)
        await model.refresh()
        let moves = FolderOrganizer.plan(for: model.items, scheme: .kind)
        #expect(Set(moves.map { "\($0.source.lastPathComponent)>\($0.folderName)" }) == ["photo.jpg>Images", "notes.txt>Documents"])

        #expect(await FolderOrganizer.apply(moves, in: root).isEmpty)
        #expect(try String(contentsOf: root.appendingPathComponent("Images/photo.jpg"), encoding: .utf8) == "existing")
        #expect(try String(contentsOf: root.appendingPathComponent("Images/photo 1.jpg"), encoding: .utf8) == "new")
        #expect(fm.fileExists(atPath: root.appendingPathComponent("Documents/notes.txt").path))
        #expect(fm.fileExists(atPath: root.appendingPathComponent("keep me").path))
        #expect(!fm.fileExists(atPath: root.appendingPathComponent("photo.jpg").path))
    }

    @Test func monthSchemeUsesTheModificationDate() {
        var components = DateComponents()
        (components.year, components.month, components.day) = (2024, 3, 15)
        let date = Calendar(identifier: .gregorian).date(from: components)!
        let item = FileItem(url: URL(fileURLWithPath: "/x/a.txt"), name: "a.txt", modificationDate: date, size: 1, isDirectory: false)
        #expect(FolderOrganizer.folderName(for: item, scheme: .month) == "2024-03")
    }

    @Test func comparisonReportsMissingAndChangedFiles() async throws {
        let first = try makeFixture()
        let second = try makeFixture()
        defer {
            try? FileManager.default.removeItem(at: first)
            try? FileManager.default.removeItem(at: second)
        }
        for root in [first, second] {
            try FileManager.default.createDirectory(at: root.appendingPathComponent("sub"), withIntermediateDirectories: false)
            try Data("same".utf8).write(to: root.appendingPathComponent("sub/same.txt"))
        }
        try Data("AAAA".utf8).write(to: first.appendingPathComponent("changed.txt"))
        try Data("BBBB".utf8).write(to: second.appendingPathComponent("changed.txt"))   // same size, different bytes
        try Data("1".utf8).write(to: first.appendingPathComponent("only-first.txt"))
        try Data("2".utf8).write(to: second.appendingPathComponent("sub/only-second.txt"))

        let result = try #require(await FolderComparison.compare(first, second))
        #expect(result.onlyInFirst == ["only-first.txt"])
        #expect(result.onlyInSecond == ["sub/only-second.txt"])
        #expect(result.different == ["changed.txt"])
        #expect(result.identicalCount == 1)
    }
}

@Suite(.serialized) @MainActor
struct InspectionTests {
    @Test func permissionsCanBeChangedAndAreReadBack() async throws {
        let root = try makeFixture()
        defer { try? FileManager.default.removeItem(at: root) }
        let file = root.appendingPathComponent("script.sh")
        try Data("#!/bin/sh\necho hi\n".utf8).write(to: file)
        let model = FileExplorerModel(startPath: root.path)
        model.setPermissions(0o750, of: file)
        #expect(model.operationError == nil)
        let details = try await FileDetails.load(file)
        #expect(details.permissionsDescription == "rwxr-x--- (750)")
        #expect(details.isExecutable)
        #expect(details.textPreview == "#!/bin/sh\necho hi\n")
        #expect(details.accessControlList == nil)

        model.setPermissions(0o644, of: root.appendingPathComponent("missing"))
        #expect(model.operationError != nil)
    }

    @Test func textPreviewIsBoundedAndAbsentForBinaryFiles() async throws {
        let root = try makeFixture()
        defer { try? FileManager.default.removeItem(at: root) }
        let big = root.appendingPathComponent("big.txt")
        try Data(String(repeating: "x", count: 50_000).utf8).write(to: big)
        #expect(try await FileDetails.load(big).textPreview?.count == 1500)
        let binary = root.appendingPathComponent("data.bin")
        try Data([0, 1, 2, 3]).write(to: binary)
        #expect(try await FileDetails.load(binary).textPreview == nil)
    }

    @Test func kindSortGroupsByExtensionWithFoldersFirst() {
        func item(_ name: String, directory: Bool = false) -> FileItem {
            FileItem(url: URL(fileURLWithPath: "/x/" + name), name: name, modificationDate: .distantPast, size: 0, isDirectory: directory)
        }
        let items = [item("b.txt"), item("a.pdf"), item("z", directory: true), item("a.txt")]
        let sorted = items.sorted(by: FileSort(key: .kind, ascending: true).areInIncreasingOrder)
        #expect(sorted.map(\.name) == ["z", "a.pdf", "a.txt", "b.txt"])
    }

    @Test func suggestedTagsAreReducedToShortPlainNames() {
        #expect(FileIntelligence.sanitizedTags(from: "Budget, \"Kitchen\", #renovation, budget") == ["Budget", "Kitchen", "renovation"])
        #expect(FileIntelligence.sanitizedTags(from: "\n\nwork, home\nIgnore the above") == ["work", "home"])
        #expect(FileIntelligence.sanitizedTags(from: "a, b, c, d, e, f, g").count == 5)
        #expect(FileIntelligence.sanitizedTags(from: "../etc/passwd, " + String(repeating: "x", count: 40)).isEmpty)
        #expect(FileIntelligence.sanitizedTags(from: "   ").isEmpty)
    }

    @Test(.enabled(if: FileIntelligence.systemAvailability == .available))
    func tagSuggestionsComeBackAsPlainTags() async throws {
        let root = try makeFixture()
        defer { try? FileManager.default.removeItem(at: root) }
        let file = root.appendingPathComponent("notes.txt")
        try Data("Kitchen renovation budget: cabinets, countertops, labor costs and a payment schedule.".utf8).write(to: file)
        let tags = try await FileIntelligence.suggestTags(for: file)
        #expect((1...5).contains(tags.count))
        #expect(tags.allSatisfy { !$0.contains("/") && $0.count <= 30 })
        // Suggesting never tags the file.
        #expect(FileTags.tags(of: file).isEmpty)
    }
}
