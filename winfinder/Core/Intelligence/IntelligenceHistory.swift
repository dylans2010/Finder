import Foundation
import Observation
import OSLog

/// One intelligence suggestion the user applied.
nonisolated struct IntelligenceHistoryEntry: Codable, Identifiable, Equatable, Sendable {
    enum Action: String, Codable, Sendable {
        case rename, addTags, batchRename
    }

    struct Rename: Codable, Equatable, Sendable {
        var oldName: String
        var newName: String
    }

    var id = UUID()
    var date = Date()
    var action: Action
    var folderPath: String
    var renames: [Rename] = []
    /// For `addTags`: the file and the tags added.
    var fileName: String?
    var tags: [String] = []
}

/// A bounded log of applied intelligence actions, persisted as JSON in
/// Application Support. Reads and writes happen off the main actor; an
/// unreadable file is logged and replaced by the next write.
@Observable
final class IntelligenceHistory {
    nonisolated static let limit = 200
    static let shared = IntelligenceHistory()

    /// Newest first.
    private(set) var entries: [IntelligenceHistoryEntry] = []
    @ObservationIgnored private let fileURL: URL?
    @ObservationIgnored private var loadTask: Task<Void, Never>?
    @ObservationIgnored private var writeTask: Task<Void, Never>?

    static var defaultFileURL: URL? {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first?
            .appendingPathComponent("Win Finder/IntelligenceHistory.json")
    }

    init(fileURL: URL? = IntelligenceHistory.defaultFileURL) {
        self.fileURL = fileURL
        guard let fileURL else { return }
        loadTask = Task { [weak self] in
            let loaded = await Self.read(fileURL)
            guard let self else { return }
            // Entries recorded while loading are newer than anything on disk.
            self.entries = Array((self.entries + loaded).prefix(Self.limit))
        }
    }

    func record(_ entry: IntelligenceHistoryEntry) {
        entries = Array(([entry] + entries).prefix(Self.limit))
        scheduleWrite()
    }

    func clear() {
        entries = []
        scheduleWrite()
    }

    /// Waits for loading and every scheduled write; used by tests.
    func waitForPendingWork() async {
        await loadTask?.value
        await writeTask?.value
    }

    private func scheduleWrite() {
        guard let fileURL else { return }
        let previous = writeTask
        let load = loadTask
        writeTask = Task { [weak self] in
            await load?.value
            await previous?.value
            // Encode the state at write time, which includes anything loaded meanwhile.
            guard let self, let data = Self.encode(self.entries) else { return }
            await Self.write(data, to: fileURL)
        }
    }

    // MARK: Format

    static func encode(_ entries: [IntelligenceHistoryEntry]) -> Data? {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        do { return try encoder.encode(entries) }
        catch {
            Log.persistence.error("Could not encode intelligence history: \(error.localizedDescription)")
            return nil
        }
    }

    /// Decodes what it can: a corrupt file yields no entries, and an entry that
    /// cannot be read is skipped without losing the others.
    nonisolated static func decode(_ data: Data) -> [IntelligenceHistoryEntry] {
        let decoder = JSONDecoder()
        do {
            return Array(try decoder.decode([Lossy].self, from: data).compactMap(\.entry).prefix(limit))
        } catch {
            Log.persistence.error("Intelligence history is unreadable: \(error.localizedDescription)")
            return []
        }
    }

    private nonisolated struct Lossy: Decodable {
        let entry: IntelligenceHistoryEntry?
        init(from decoder: any Decoder) throws {
            entry = try? IntelligenceHistoryEntry(from: decoder)
        }
    }

    @concurrent
    private nonisolated static func read(_ url: URL) async -> [IntelligenceHistoryEntry] {
        guard FileManager.default.fileExists(atPath: url.path) else { return [] }
        do { return decode(try Data(contentsOf: url)) }
        catch {
            Log.persistence.error("Could not read \(url.path, privacy: .private): \(error.localizedDescription)")
            return []
        }
    }

    @concurrent
    private nonisolated static func write(_ data: Data, to url: URL) async {
        do {
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try data.write(to: url, options: .atomic)
        } catch {
            Log.persistence.error("Could not write \(url.path, privacy: .private): \(error.localizedDescription)")
        }
    }
}
