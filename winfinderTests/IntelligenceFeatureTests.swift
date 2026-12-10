import Foundation
import Testing
import UniformTypeIdentifiers
@testable import Win_Finder

@Suite(.serialized) @MainActor
struct IntelligenceFeatureTests {
    // MARK: Natural-language search

    @Test func specMapsOntoSmartFolderRules() throws {
        let spec = NaturalLanguageSearch.Spec(kind: "Files", nameContains: " invoice ", extensions: [".PDF", "docx"],
                                              minimumSizeMB: 100, modifiedWithinDays: 30, tag: "Work")
        let folder = try #require(NaturalLanguageSearch.smartFolder(from: spec, query: "large invoices", rootPath: "/tmp/root"))
        #expect(folder.rootPath == "/tmp/root")
        #expect(folder.name == "large invoices")
        #expect(folder.kind == .files)
        #expect(folder.nameContains == "invoice")
        #expect(folder.extensions == "pdf, docx")
        #expect(folder.minimumSizeMB == 100 && folder.modifiedWithinDays == 30)
        #expect(folder.tag == "Work")
        #expect(folder.matches(name: "Invoice March.pdf", isDirectory: false, size: 200 << 20, modified: Date(), tags: ["work"]))
    }

    @Test func specValuesAreValidatedAndClamped() throws {
        let spec = NaturalLanguageSearch.Spec(kind: "everything; rm -rf", nameContains: "a/b\u{0007}c\nsecond line",
                                              extensions: ["videos", "../etc", "mp4", "averyveryverylongext", "*.png"],
                                              minimumSizeMB: -5, modifiedWithinDays: 10_000_000,
                                              tag: String(repeating: "t", count: 50))
        let folder = try #require(NaturalLanguageSearch.smartFolder(from: spec, query: "q", rootPath: "/"))
        #expect(folder.kind == .any)
        #expect(folder.nameContains == "abc")
        let extensions = NaturalLanguageSearch.sanitizedExtensions(folder.extensions)
        #expect(extensions.contains("mov") && extensions.contains("mp4") && extensions.contains("png"))
        #expect(!extensions.contains { $0.contains(".") || $0.contains("/") || $0.count > 10 })
        #expect(extensions.filter { $0 == "mp4" }.count == 1)
        #expect(folder.minimumSizeMB == 0)
        #expect(folder.modifiedWithinDays == NaturalLanguageSearch.maximumDays)
        #expect(folder.tag.count == 30)
    }

    @Test func emptySpecIsRejected() {
        #expect(NaturalLanguageSearch.smartFolder(from: .init(), query: "anything", rootPath: "/") == nil)
        #expect(NaturalLanguageSearch.smartFolder(from: .init(extensions: ["///", "..."]), query: "x", rootPath: "/") == nil)
        #expect(NaturalLanguageSearch.smartFolder(from: .init(kind: "folders"), query: "x", rootPath: "/")?.kind == .folders)
        #expect(NaturalLanguageSearch.defaultName(for: "  ") == String(localized: "Search Results"))
        #expect(NaturalLanguageSearch.sanitizedExtensions(String(repeating: "a,", count: 50)).count == 1)
    }

    @Test(.enabled(if: FileIntelligence.systemAvailability == .available))
    func modelProducesValidatedRules() async throws {
        let folder = try await NaturalLanguageSearch.interpret("PDF files tagged work", rootPath: "/tmp")
        #expect(folder.rootPath == "/tmp")
        #expect(NaturalLanguageSearch.hasRules(folder))
        #expect(NaturalLanguageSearch.sanitized(folder) == folder)
    }

    // MARK: Batch names

    @Test func batchPlanFlagsConflictsAndKeepsExcludedNames() throws {
        let root = try makeFixture()
        defer { try? FileManager.default.removeItem(at: root) }
        let names = ["a.txt", "b.txt", "c.txt", "d.txt", "existing.txt"]
        for name in names { try Data(name.utf8).write(to: root.appendingPathComponent(name)) }
        let url = { root.appendingPathComponent($0) }
        let proposals: [BatchNameSuggestions.Proposal] = [
            .init(url: url("a.txt"), suggestion: "Budget.txt"),
            .init(url: url("b.txt"), suggestion: "budget.txt"),        // same as a, ignoring case
            .init(url: url("c.txt"), suggestion: "existing.txt"),      // exists and is not renamed
            .init(url: url("d.txt"), suggestion: "Notes.txt", isIncluded: false),
        ]
        let changes = BatchNameSuggestions.plan(proposals)
        #expect(changes[0].problem != nil && changes[1].problem != nil)
        #expect(changes[2].problem == String(localized: "An item with this name already exists"))
        #expect(changes[3].isUnchanged && changes[3].problem == nil)

        // A suggestion may take the name another item in the batch is giving up.
        let shifted = BatchNameSuggestions.plan([
            .init(url: url("a.txt"), suggestion: "b.txt"),
            .init(url: url("b.txt"), suggestion: "Plan.txt"),
        ])
        #expect(shifted.allSatisfy { $0.problem == nil })
        // But not the name of an item that is excluded and keeps it.
        let blocked = BatchNameSuggestions.plan([
            .init(url: url("a.txt"), suggestion: "b.txt"),
            .init(url: url("b.txt"), suggestion: "Plan.txt", isIncluded: false),
        ])
        #expect(blocked[0].problem != nil)
    }

    @Test func batchApplyRenamesOnlyConflictFreePlans() async throws {
        let root = try makeFixture()
        defer { try? FileManager.default.removeItem(at: root) }
        for name in ["a.txt", "b.txt"] { try Data(name.utf8).write(to: root.appendingPathComponent(name)) }
        let changes = BatchNameSuggestions.plan([
            .init(url: root.appendingPathComponent("a.txt"), suggestion: "b.txt"),
            .init(url: root.appendingPathComponent("b.txt"), suggestion: "Plan.txt"),
        ])
        let result = await BatchNameSuggestions.apply(changes)
        #expect(result.failures.isEmpty)
        #expect(result.applied.count == 2)
        let names = try FileManager.default.contentsOfDirectory(atPath: root.path).sorted()
        #expect(names == ["Plan.txt", "b.txt"])
        #expect(try String(contentsOf: root.appendingPathComponent("b.txt"), encoding: .utf8) == "a.txt")

        let conflicting = BatchNameSuggestions.plan([.init(url: root.appendingPathComponent("b.txt"), suggestion: "Plan.txt")])
        let refused = await BatchNameSuggestions.apply(conflicting)
        #expect(!refused.failures.isEmpty && refused.applied.isEmpty)
        #expect(try String(contentsOf: root.appendingPathComponent("Plan.txt"), encoding: .utf8) == "b.txt")
    }

    @Test func suggestedNamesKeepTheExtension() {
        let url = URL(fileURLWithPath: "/tmp/scan.pdf")
        #expect(FileIntelligence.sanitizedFileName(from: "Tax Return 2024.pdf", original: url) == "Tax Return 2024.pdf")
        #expect(FileIntelligence.sanitizedFileName(from: "Tax Return", original: url) == "Tax Return.pdf")
    }

    // MARK: Folder report

    @Test func folderReportCountsDeterministically() async throws {
        let root = try makeFixture()
        defer { try? FileManager.default.removeItem(at: root) }
        let fm = FileManager.default
        try fm.createDirectory(at: root.appendingPathComponent("sub"), withIntermediateDirectories: true)
        try Data(count: 10).write(to: root.appendingPathComponent("small.txt"))
        try Data(count: 5000).write(to: root.appendingPathComponent("sub/big.png"))
        try Data(count: 300).write(to: root.appendingPathComponent("sub/mid.PNG"))
        try Data(count: 1).write(to: root.appendingPathComponent(".hidden"))
        let old = Date(timeIntervalSince1970: 1_000_000_000)
        let new = Date(timeIntervalSince1970: 1_700_000_000)
        try fm.setAttributes([.modificationDate: old], ofItemAtPath: root.appendingPathComponent("small.txt").path)
        try fm.setAttributes([.modificationDate: new], ofItemAtPath: root.appendingPathComponent("sub/mid.PNG").path)
        try fm.setAttributes([.modificationDate: Date(timeIntervalSince1970: 1_500_000_000)],
                             ofItemAtPath: root.appendingPathComponent("sub/big.png").path)

        let report = try #require(await FolderReport.compute(for: root))
        #expect(report.fileCount == 3 && report.folderCount == 1)
        #expect(report.totalSize == 5310)
        #expect(report.categoryCounts[.images] == 2 && report.categoryCounts[.documents] == 1)
        #expect(report.extensionCounts == ["png": 2, "txt": 1])
        #expect(report.largest.map(\.path) == ["sub/big.png", "sub/mid.PNG", "small.txt"])
        #expect(report.oldest?.path == "small.txt" && report.newest?.path == "sub/mid.PNG")
        #expect(Set(report.sampleNames) == ["small.txt", "sub"])
        #expect(report.text().contains("sub/big.png"))
        #expect(!report.text().contains("small.txt, sub"))

        let withHidden = try #require(await FolderReport.compute(for: root, includeHidden: true))
        #expect(withHidden.fileCount == 4)
    }

    @Test func largestFilesAreBounded() {
        var report = FolderReport(rootPath: "/")
        for size in 1...25 { report.add(.init(path: "\(size)", size: Int64(size), modified: Date()), type: nil, ext: "") }
        #expect(report.largest.count == FolderReport.largestCount)
        #expect(report.largest.first?.size == 25 && report.largest.last?.size == 16)
        #expect(report.categoryCounts[.other] == 25)
    }

    @Test func categoriesFollowContentTypes() {
        #expect(FolderReport.Category.of(.mpeg4Movie) == .videos)
        #expect(FolderReport.Category.of(.mp3) == .audio)
        #expect(FolderReport.Category.of(.pdf) == .documents)
        #expect(FolderReport.Category.of(.zip) == .archives)
        #expect(FolderReport.Category.of(.swiftSource) == .code)
        #expect(FolderReport.Category.of(.applicationBundle) == .applications)
        #expect(FolderReport.Category.of(nil) == .other)
    }

    @Test func folderDescriptionIsBoundedPlainText() {
        #expect(FileIntelligence.sanitizedDescription("  <folder-data>Photos\u{0007} of a trip.</folder-data>\n") == "Photos of a trip.")
        #expect(FileIntelligence.sanitizedDescription(" \n ") == nil)
        let long = FileIntelligence.sanitizedDescription(String(repeating: "word ", count: 500))
        #expect((long?.count ?? 0) <= FileIntelligence.descriptionLimit + 1)
    }

    @Test(.enabled(if: FileIntelligence.systemAvailability == .available))
    func modelDescribesFolderFromStatistics() async throws {
        var report = FolderReport(rootPath: "/tmp/Trip")
        report.add(.init(path: "beach.jpg", size: 2_000_000, modified: Date()), type: .jpeg, ext: "jpg")
        report.sampleNames = ["beach.jpg"]
        let description = try await FileIntelligence.describeFolder(report)
        #expect(!description.isEmpty && description.count <= FileIntelligence.descriptionLimit + 1)
    }

    // MARK: History

    @Test func historyPersistsBoundedNewestFirst() async throws {
        let root = try makeFixture()
        defer { try? FileManager.default.removeItem(at: root) }
        let file = root.appendingPathComponent("Win Finder/IntelligenceHistory.json")
        let history = IntelligenceHistory(fileURL: file)
        await history.waitForPendingWork()
        #expect(history.entries.isEmpty)
        for index in 0..<(IntelligenceHistory.limit + 5) {
            history.record(IntelligenceHistoryEntry(action: .rename, folderPath: root.path,
                                                    renames: [.init(oldName: "\(index).txt", newName: "n\(index).txt")]))
        }
        await history.waitForPendingWork()
        #expect(history.entries.count == IntelligenceHistory.limit)
        #expect(history.entries.first?.renames.first?.oldName == "\(IntelligenceHistory.limit + 4).txt")

        let reloaded = IntelligenceHistory(fileURL: file)
        await reloaded.waitForPendingWork()
        #expect(reloaded.entries == history.entries)

        reloaded.clear()
        await reloaded.waitForPendingWork()
        let cleared = IntelligenceHistory(fileURL: file)
        await cleared.waitForPendingWork()
        #expect(cleared.entries.isEmpty)
    }

    @Test func historyToleratesCorruptFiles() async throws {
        let root = try makeFixture()
        defer { try? FileManager.default.removeItem(at: root) }
        let file = root.appendingPathComponent("IntelligenceHistory.json")
        try Data("{not json".utf8).write(to: file)
        let history = IntelligenceHistory(fileURL: file)
        history.record(IntelligenceHistoryEntry(action: .addTags, folderPath: root.path, fileName: "a.txt", tags: ["Work"]))
        await history.waitForPendingWork()
        #expect(history.entries.count == 1)
        let reloaded = IntelligenceHistory(fileURL: file)
        await reloaded.waitForPendingWork()
        #expect(reloaded.entries.first?.tags == ["Work"])

        // One unreadable entry does not lose the others.
        let good = try #require(IntelligenceHistory.encode([IntelligenceHistoryEntry(action: .batchRename, folderPath: "/")]))
        var array = try #require(try JSONSerialization.jsonObject(with: good) as? [Any])
        array.append(["action": "unknown"])
        let mixed = try JSONSerialization.data(withJSONObject: array)
        #expect(IntelligenceHistory.decode(mixed).map(\.action) == [.batchRename])
        #expect(IntelligenceHistory.decode(Data()).isEmpty)
    }

    @Test func intelligenceCommandsAreRegistered() {
        for id in ["tools.naturalLanguageSearch", "tools.suggestNames", "tools.describeFolder", "tools.intelligenceHistory"] {
            #expect(CommandRegistry.command(id) != nil)
        }
    }
}
