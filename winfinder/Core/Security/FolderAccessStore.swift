import AppKit
import Observation
import OSLog

/// Folders the user has explicitly authorized through the system open panel.
///
/// Choosing a folder in `NSOpenPanel` is the user's consent for Win Finder to read
/// it. A bookmark of each choice is persisted and re-activated at launch. Where
/// macOS honours it (always in a sandboxed build; for user-selected folders in this
/// non-sandboxed build), that carries the authorization across launches. Where it
/// does not, the folder simply reports "access not allowed" again and the user is
/// offered the same choices; nothing is assumed.
@Observable
final class FolderAccessStore {
    private(set) var authorizedPaths: [String] = []

    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private var activeURLs: [String: URL] = [:]

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    private var bookmarks: [String: Data] {
        get { defaults.dictionary(forKey: PreferenceKey.folderBookmarks) as? [String: Data] ?? [:] }
        set { defaults.set(newValue, forKey: PreferenceKey.folderBookmarks) }
    }

    /// Re-activates saved authorizations. Bookmarks that no longer resolve are dropped.
    func restore() {
        var stored = bookmarks
        for (path, data) in stored {
            var isStale = false
            do {
                let url = try Self.resolve(data, isStale: &isStale)
                activate(url, key: path)
                if isStale { stored[path] = try Self.makeBookmark(for: url) }
            } catch {
                Log.security.error("Dropping folder authorization that no longer resolves: \(error.localizedDescription)")
                stored[path] = nil
            }
        }
        bookmarks = stored
        authorizedPaths = stored.keys.sorted()
    }

    /// Asks the user to authorize a folder, starting at `suggested`.
    /// Returns the folder they chose, or nil if they cancelled.
    func requestAccess(startingAt suggested: URL?, in window: NSWindow?) async -> URL? {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = false
        panel.directoryURL = suggested
        panel.prompt = String(localized: "Grant Access")
        panel.message = String(localized: "Choose the folder Win Finder may access.")
        let response = if let window { await panel.beginSheetModal(for: window) } else { panel.runModal() }
        guard response == .OK, let url = panel.url else { return nil }
        do {
            var stored = bookmarks
            stored[url.path] = try Self.makeBookmark(for: url)
            bookmarks = stored
            authorizedPaths = stored.keys.sorted()
        } catch {
            // Access still holds for this session; it just will not be remembered.
            Log.security.error("Could not save folder authorization: \(error.localizedDescription)")
        }
        activate(url, key: url.path)
        return url
    }

    func revoke(_ path: String) {
        activeURLs.removeValue(forKey: path)?.stopAccessingSecurityScopedResource()
        var stored = bookmarks
        stored[path] = nil
        bookmarks = stored
        authorizedPaths = stored.keys.sorted()
    }

    private func activate(_ url: URL, key: String) {
        guard activeURLs[key] == nil else { return }
        // Returns false outside the sandbox when there is no scope to activate; harmless.
        if url.startAccessingSecurityScopedResource() { activeURLs[key] = url }
    }

    private static func makeBookmark(for url: URL) throws -> Data {
        do {
            return try url.bookmarkData(options: .withSecurityScope, includingResourceValuesForKeys: nil, relativeTo: nil)
        } catch {
            // Security-scoped bookmarks can be unavailable to a non-sandboxed process.
            return try url.bookmarkData(options: [], includingResourceValuesForKeys: nil, relativeTo: nil)
        }
    }

    private static func resolve(_ data: Data, isStale: inout Bool) throws -> URL {
        do {
            return try URL(resolvingBookmarkData: data, options: .withSecurityScope, relativeTo: nil, bookmarkDataIsStale: &isStale)
        } catch {
            return try URL(resolvingBookmarkData: data, options: [], relativeTo: nil, bookmarkDataIsStale: &isStale)
        }
    }
}
