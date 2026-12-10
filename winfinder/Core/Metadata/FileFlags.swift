import Foundation

/// The Locked and Hidden flags of items, and batch metadata changes for Get Info.
nonisolated enum FileFlags {
    /// Above this many items, batch changes ask for confirmation first.
    static let confirmationThreshold = 20

    static func needsConfirmation(itemCount: Int) -> Bool { itemCount > confirmationThreshold }

    static func setLocked(_ locked: Bool, on url: URL) throws {
        var values = URLResourceValues()
        values.isUserImmutable = locked
        var url = url
        try url.setResourceValues(values)
    }

    /// A locked item cannot be changed, so it is unlocked for the change and locked again.
    static func setHidden(_ hidden: Bool, on url: URL) throws {
        let wasLocked = (try? url.resourceValues(forKeys: [.isUserImmutableKey]).isUserImmutable) ?? false
        if wasLocked { try setLocked(false, on: url) }
        defer { if wasLocked { try? setLocked(true, on: url) } }
        var values = URLResourceValues()
        values.isHidden = hidden
        var url = url
        try url.setResourceValues(values)
    }

    enum Flag: Sendable { case locked, hidden }

    @concurrent
    static func set(_ flag: Flag, to value: Bool, on url: URL) async throws {
        switch flag {
        case .locked: try setLocked(value, on: url)
        case .hidden: try setHidden(value, on: url)
        }
    }

    @concurrent
    static func setTags(_ tags: [String], on url: URL) async throws {
        try FileTags.setTags(tags, on: url)
    }

    /// Locks or unlocks every item. Returns one message per failure.
    @concurrent
    static func setLocked(_ locked: Bool, on urls: [URL]) async -> [String] {
        var failures: [String] = []
        for url in urls {
            if Task.isCancelled { break }
            do { try setLocked(locked, on: url) }
            catch { failures.append("\(url.path): \(error.localizedDescription)") }
        }
        return failures
    }

    /// Adds tags to each item's existing ones, keeping them unique. Returns one message per failure.
    @concurrent
    static func addTags(_ tags: [String], to urls: [URL]) async -> [String] {
        var failures: [String] = []
        for url in urls {
            if Task.isCancelled { break }
            do {
                let merged = FileTags.parse((FileTags.tags(of: url) + tags).joined(separator: ","))
                try FileTags.setTags(merged, on: url)
            } catch {
                failures.append("\(url.path): \(error.localizedDescription)")
            }
        }
        return failures
    }

    nonisolated struct KindCount: Sendable, Equatable, Hashable {
        let kind: String
        let count: Int
    }

    /// How many items there are of each kind, most common first.
    @concurrent
    static func kindCounts(of urls: [URL]) async -> [KindCount] {
        var counts: [String: Int] = [:]
        for url in urls {
            let kind = (try? url.resourceValues(forKeys: [.localizedTypeDescriptionKey]).localizedTypeDescription)
                ?? String(localized: "Unknown")
            counts[kind, default: 0] += 1
        }
        return counts.map { KindCount(kind: $0.key, count: $0.value) }
            .sorted { $0.count != $1.count ? $0.count > $1.count : $0.kind.localizedStandardCompare($1.kind) == .orderedAscending }
    }
}
