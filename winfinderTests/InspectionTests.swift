import AppKit
import Darwin
import Foundation
import Testing
@testable import Win_Finder

@Suite @MainActor
struct FolderStatisticsExtrasTests {
    private func write(_ size: Int, to url: URL, modified: Date) throws {
        try Data(count: size).write(to: url)
        try FileManager.default.setAttributes([.modificationDate: modified], ofItemAtPath: url.path)
    }

    @Test func largestFilesTypesEmptyFoldersAndRecentItemsInOnePass() async throws {
        let root = try makeFixture()
        defer { try? FileManager.default.removeItem(at: root) }
        let fm = FileManager.default
        let sub = root.appendingPathComponent("sub")
        try fm.createDirectory(at: sub, withIntermediateDirectories: false)
        try fm.createDirectory(at: root.appendingPathComponent("empty"), withIntermediateDirectories: false)
        let onlyStore = root.appendingPathComponent("store-only")
        try fm.createDirectory(at: onlyStore, withIntermediateDirectories: false)
        try fm.createDirectory(at: sub.appendingPathComponent("nested-empty"), withIntermediateDirectories: false)
        let base = Date(timeIntervalSince1970: 1_600_000_000)
        for index in 0..<7 {
            try write((index + 1) * 10, to: root.appendingPathComponent("f\(index).txt"), modified: base.addingTimeInterval(Double(index)))
        }
        try write(1000, to: sub.appendingPathComponent("big.PNG"), modified: base.addingTimeInterval(100))
        try write(5, to: sub.appendingPathComponent("README"), modified: base)
        try write(1, to: onlyStore.appendingPathComponent(".DS_Store"), modified: base)

        let statistics = try #require(await FolderStatistics.compute(for: root))
        #expect(statistics.fileCount == 10)
        #expect(statistics.folderCount == 4)
        #expect(statistics.hiddenCount == 1)
        #expect(statistics.totalSize == 280 + 1000 + 5 + 1)
        #expect(statistics.largestFiles.map(\.url.lastPathComponent) == ["big.PNG", "f6.txt", "f5.txt", "f4.txt", "f3.txt"])
        #expect(statistics.largestFiles.map(\.size) == [1000, 70, 60, 50, 40])
        #expect(statistics.extensionCounts == [
            .init(pathExtension: "txt", count: 7), .init(pathExtension: "", count: 2), .init(pathExtension: "png", count: 1),
        ])
        #expect(statistics.emptyFolderCount == 3)
        #expect(statistics.recentItems.count == FolderStatistics.recentItemLimit)
        #expect(statistics.recentItems.first?.url.lastPathComponent != nil)
        let dates = statistics.recentItems.map(\.modified)
        #expect(dates == dates.sorted(by: >))
        // Folders were just modified by the fixture, so they are the newest items.
        #expect(statistics.recentItems.contains { $0.url.lastPathComponent == "sub" })
    }

    @Test func extensionCountsKeepTheTopEight() async throws {
        let root = try makeFixture()
        defer { try? FileManager.default.removeItem(at: root) }
        for index in 0..<10 {
            for copy in 0...index { try Data().write(to: root.appendingPathComponent("\(copy).e\(index)")) }
        }
        let statistics = try #require(await FolderStatistics.compute(for: root))
        #expect(statistics.extensionCounts.count == FolderStatistics.extensionLimit)
        #expect(statistics.extensionCounts.first == .init(pathExtension: "e9", count: 10))
        #expect(statistics.extensionCounts.last == .init(pathExtension: "e2", count: 3))
        #expect(statistics.emptyFolderCount == 0)
    }

    @Test func cancelledComputationReturnsNil() async throws {
        let root = try makeFixture()
        defer { try? FileManager.default.removeItem(at: root) }
        try Data().write(to: root.appendingPathComponent("a"))
        let task = Task { await FolderStatistics.compute(for: root) }
        task.cancel()
        #expect(await task.value == nil)
    }
}

@Suite @MainActor
struct ExtendedAttributeTests {
    private func set(_ name: String, _ data: Data, on url: URL) throws {
        let result = data.withUnsafeBytes { setxattr(url.path, name, $0.baseAddress, data.count, 0, 0) }
        try #require(result == 0)
    }

    @Test func listsNamesAndReadsValues() async throws {
        let root = try makeFixture()
        defer { try? FileManager.default.removeItem(at: root) }
        let file = root.appendingPathComponent("a.txt")
        try Data("x".utf8).write(to: file)
        // The system may add its own attributes (e.g. provenance) to files a sandboxed app writes.
        let baseline = try ExtendedAttributes.names(of: file)
        #expect(!baseline.contains("com.example.a"))
        try set("com.example.b", Data("two".utf8), on: file)
        try set("com.example.a", Data("one".utf8), on: file)
        let names = try ExtendedAttributes.names(of: file)
        #expect(names == (baseline + ["com.example.a", "com.example.b"]).sorted())
        #expect(ExtendedAttributes.value("com.example.b", of: file) == Data("two".utf8))
        #expect(ExtendedAttributes.value("com.example.missing", of: file) == nil)
        #expect(throws: (any Error).self) { try ExtendedAttributes.names(of: root.appendingPathComponent("missing")) }
    }

    @Test func loadsQuarantineAndWhereFroms() async throws {
        let root = try makeFixture()
        defer { try? FileManager.default.removeItem(at: root) }
        let file = root.appendingPathComponent("download.zip")
        try Data("x".utf8).write(to: file)
        try set(ExtendedAttributes.quarantineName, Data("0083;5f5e1000;Safari;0B1C2D3E-1111-2222-3333-444455556666".utf8), on: file)
        let sources = ["https://example.com/download.zip", "https://example.com/"]
        let plist = try PropertyListSerialization.data(fromPropertyList: sources, format: .binary, options: 0)
        try set(ExtendedAttributes.whereFromsName, plist, on: file)

        let info = await ExtendedAttributeInfo.load(file)
        #expect(info.names.contains(ExtendedAttributes.quarantineName))
        #expect(info.whereFroms == sources)
        let quarantine = try #require(info.quarantine)
        #expect(quarantine.agent == "Safari")
        #expect(quarantine.date == Date(timeIntervalSince1970: 0x5f5e1000))
        #expect(!info.isEmpty)
    }

    @Test func plainFileHasNoAttributeInfo() async throws {
        let root = try makeFixture()
        defer { try? FileManager.default.removeItem(at: root) }
        let file = root.appendingPathComponent("plain.txt")
        try Data("x".utf8).write(to: file)
        let info = await ExtendedAttributeInfo.load(file)
        #expect(!info.names.contains { $0.hasPrefix("com.example.") })
        #expect(info.whereFroms.isEmpty)
    }
}

@Suite @MainActor
struct QuarantineParsingTests {
    @Test func decodesAllFields() throws {
        let info = try #require(QuarantineInfo("0081;5f5e1000;Google Chrome;ABCDEF01-2345-6789-ABCD-EF0123456789"))
        #expect(info.flags == 0x81)
        #expect(info.date == Date(timeIntervalSince1970: 1_600_000_000))
        #expect(info.agent == "Google Chrome")
        #expect(info.eventID == "ABCDEF01-2345-6789-ABCD-EF0123456789")
        #expect(!info.isUserApproved)
    }

    @Test func toleratesMissingFieldsAndTrailingNul() throws {
        let info = try #require(QuarantineInfo("00c1;5f5e1000;;\0"))
        #expect(info.isUserApproved)
        #expect(info.agent == nil)
        #expect(info.eventID == nil)
        let short = try #require(QuarantineInfo("0001"))
        #expect(short.date == nil)
    }

    @Test func rejectsGarbage() {
        #expect(QuarantineInfo("") == nil)
        #expect(QuarantineInfo("zz;1;a;b") == nil)
    }
}

@Suite(.serialized) @MainActor
struct FileFlagTests {
    private func values(_ url: URL) throws -> URLResourceValues {
        var url = url
        url.removeAllCachedResourceValues()
        return try url.resourceValues(forKeys: [.isUserImmutableKey, .isHiddenKey])
    }

    @Test func togglesLockedAndHidden() async throws {
        let root = try makeFixture()
        let file = root.appendingPathComponent("a.txt")
        defer {
            try? FileFlags.setLocked(false, on: file)
            try? FileManager.default.removeItem(at: root)
        }
        try Data("x".utf8).write(to: file)

        try await FileFlags.set(.locked, to: true, on: file)
        #expect(try values(file).isUserImmutable == true)
        #expect(throws: (any Error).self) { try Data("y".utf8).write(to: file) }
        // Hiding a locked item keeps it locked.
        try await FileFlags.set(.hidden, to: true, on: file)
        #expect(try values(file).isHidden == true)
        #expect(try values(file).isUserImmutable == true)
        try await FileFlags.set(.locked, to: false, on: file)
        try await FileFlags.set(.hidden, to: false, on: file)
        #expect(try values(file).isUserImmutable == false)
        #expect(try values(file).isHidden == false)
        let details = try await FileDetails.load(file)
        #expect(!details.isLocked && !details.isHidden)
    }

    @Test func batchLockAndTagsReportFailures() async throws {
        let root = try makeFixture()
        let files = (0..<3).map { root.appendingPathComponent("\($0).txt") }
        defer {
            for file in files { try? FileFlags.setLocked(false, on: file) }
            try? FileManager.default.removeItem(at: root)
        }
        for file in files { try Data().write(to: file) }
        try FileTags.setTags(["Work"], on: files[0])

        #expect(await FileFlags.addTags(["Urgent", "work"], to: files).isEmpty)
        #expect(Set(FileTags.tags(of: files[0])) == ["Work", "Urgent"])
        #expect(FileTags.tags(of: files[1]) == ["Urgent", "work"])

        #expect(await FileFlags.setLocked(true, on: files).isEmpty)
        #expect(try files.allSatisfy { try values($0).isUserImmutable == true })
        let missing = root.appendingPathComponent("missing")
        #expect(await FileFlags.setLocked(false, on: files + [missing]).count == 1)
        #expect(try files.allSatisfy { try values($0).isUserImmutable == false })
    }

    @Test func kindCountsAndConfirmationThreshold() async throws {
        let root = try makeFixture()
        defer { try? FileManager.default.removeItem(at: root) }
        let urls = ["a.txt", "b.txt", "c.pdf"].map { root.appendingPathComponent($0) }
        for url in urls { try Data().write(to: url) }
        let counts = await FileFlags.kindCounts(of: urls + [root])
        #expect(counts.map(\.count) == [2, 1, 1])
        #expect(counts.reduce(0) { $0 + $1.count } == 4)
        #expect(!FileFlags.needsConfirmation(itemCount: 20))
        #expect(FileFlags.needsConfirmation(itemCount: 21))
    }
}

@Suite @MainActor
struct InspectorPresentationTests {
    @Test func sectionExpansionDefaultsAndPersists() {
        let (defaults, _) = makeDefaults()
        #expect(InspectorSection.general.isExpanded(in: defaults))
        #expect(InspectorSection.permissions.isExpanded(in: defaults))
        for section in [InspectorSection.moreInfo, .checksum, .intelligence, .preview, .contents] {
            #expect(!section.isExpanded(in: defaults))
        }
        InspectorSection.checksum.setExpanded(true, in: defaults)
        InspectorSection.general.setExpanded(false, in: defaults)
        #expect(InspectorSection.checksum.isExpanded(in: defaults))
        #expect(!InspectorSection.general.isExpanded(in: defaults))
        #expect(Set(InspectorSection.allCases.map(\.preferenceKey)).count == InspectorSection.allCases.count)
    }

    @Test func tagColorsMatchStandardLabels() {
        let labels = ["None", "Gray", "Green", "Red"]
        let colors: [NSColor] = [.clear, .gray, .green, .red]
        #expect(TagColors.color(for: "red", labels: labels, colors: colors) == .red)
        #expect(TagColors.color(for: "None", labels: labels, colors: colors) == nil)
        #expect(TagColors.color(for: "Work", labels: labels, colors: colors) == nil)
    }

    @Test func summaryIncludesShownFields() async throws {
        let root = try makeFixture()
        defer { try? FileManager.default.removeItem(at: root) }
        let file = root.appendingPathComponent("note.txt")
        try Data("hello".utf8).write(to: file)
        try FileTags.setTags(["Work"], on: file)
        let details = try await FileDetails.load(file)
        var attributes = ExtendedAttributeInfo()
        attributes.whereFroms = ["https://example.com"]
        attributes.names = ["com.example.a"]
        var statistics = FolderStatistics()
        statistics.fileCount = 3
        statistics.extensionCounts = [.init(pathExtension: "", count: 3)]
        let text = FileInfoSummary.text(details: details, attributes: attributes, statistics: statistics)
        let lines = text.split(separator: "\n").map(String.init)
        #expect(lines.first == "note.txt")
        #expect(lines.contains("Tags: Work"))
        #expect(lines.contains("Where: \(root.path)"))
        #expect(lines.contains("Locked: No"))
        #expect(lines.contains("Files: 3"))
        #expect(lines.contains("Where From: https://example.com"))
        #expect(lines.contains("Extended Attributes: com.example.a"))
        #expect(lines.contains { $0.hasPrefix("File Types: No Extension 3") })
        #expect(lines.contains { $0.hasPrefix("Mode: ") })
    }
}
