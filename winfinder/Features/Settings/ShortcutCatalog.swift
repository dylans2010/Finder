import Foundation

/// Every keyboard shortcut Win Finder defines: the registered commands plus the
/// keys the file list handles itself. Read-only; shortcuts are fixed.
enum ShortcutCatalog {
    struct Entry: Identifiable, Equatable {
        let id: String
        let title: String
        let category: String
        /// e.g. "⇧⌘G"; nil for commands without a shortcut.
        let keys: String?
    }

    static var fileListCategory: String { String(localized: "File List") }

    /// Keys handled by the file list rather than by a menu command.
    static var fileListEntries: [Entry] {
        [
            (String(localized: "Open"), "↩"),
            (String(localized: "Quick Look"), "Space"),
            (String(localized: "Move to Trash"), "⌫"),
            (String(localized: "Delete Permanently"), "⇧⌫"),
            (String(localized: "Back"), "⌥←"),
            (String(localized: "Forward"), "⌥→"),
            (String(localized: "Copy"), "⌘C"),
            (String(localized: "Cut"), "⌘X"),
            (String(localized: "Paste"), "⌘V"),
            (String(localized: "Show Hidden Files"), "⇧⌘."),
        ].map { Entry(id: "list.\($0.1)", title: $0.0, category: fileListCategory, keys: $0.1) }
    }

    static var commandEntries: [Entry] {
        CommandRegistry.all.map {
            Entry(id: $0.id, title: $0.title, category: $0.category.title, keys: $0.shortcutDescription)
        }
    }

    static var all: [Entry] { commandEntries + fileListEntries }

    /// Shortcuts assigned to more than one entry, with the entries that share each.
    /// Plain ⌫ in the file list and ⌘⌫ for the Trash command are different keys.
    static func conflicts(in entries: [Entry] = all) -> [String: [Entry]] {
        Dictionary(grouping: entries.filter { $0.keys != nil }, by: { $0.keys ?? "" }).filter { $1.count > 1 }
    }

    /// Entries whose title, category or keys contain `query` (all when empty).
    static func filter(_ entries: [Entry], query: String) -> [Entry] {
        let query = query.trimmingCharacters(in: .whitespaces)
        guard !query.isEmpty else { return entries }
        return entries.filter {
            $0.title.localizedCaseInsensitiveContains(query) || $0.category.localizedCaseInsensitiveContains(query)
                || ($0.keys?.localizedCaseInsensitiveContains(query) ?? false)
        }
    }
}
