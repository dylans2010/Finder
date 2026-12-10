import SwiftUI

/// Reference list of keyboard shortcuts (Help ▸ Keyboard Shortcuts). Menu commands
/// are read from `CommandRegistry`, so this list cannot drift from the menus.
struct KeyboardShortcutsView: View {
    private struct Shortcut: Identifiable {
        let label: String
        let keys: String
        var id: String { label + keys }
    }

    /// Keys handled by the file list itself rather than by a menu command.
    private let fileListShortcuts = [
        Shortcut(label: String(localized: "Open"), keys: "↩"),
        Shortcut(label: String(localized: "Quick Look"), keys: "Space"),
        Shortcut(label: String(localized: "Delete"), keys: "⌫"),
        Shortcut(label: String(localized: "Delete Permanently"), keys: "⇧⌫"),
        Shortcut(label: String(localized: "Back"), keys: "⌥←"),
        Shortcut(label: String(localized: "Forward"), keys: "⌥→"),
        Shortcut(label: String(localized: "Copy"), keys: "⌘C"),
        Shortcut(label: String(localized: "Cut"), keys: "⌘X"),
        Shortcut(label: String(localized: "Paste"), keys: "⌘V"),
        Shortcut(label: String(localized: "Show Hidden Files"), keys: "⇧⌘."),
    ]

    private func shortcuts(in category: AppCommand.Category) -> [Shortcut] {
        CommandRegistry.all.filter { $0.category == category }.compactMap { command in
            command.shortcutDescription.map { Shortcut(label: command.title, keys: $0) }
        }
    }

    var body: some View {
        Form {
            section(String(localized: "Files and Folders"), fileListShortcuts)
            ForEach(AppCommand.Category.allCases, id: \.self) { category in
                section(category.title, shortcuts(in: category))
            }
        }
        .formStyle(.grouped)
        .frame(width: 380, height: 520)
    }

    @ViewBuilder
    private func section(_ title: String, _ shortcuts: [Shortcut]) -> some View {
        if !shortcuts.isEmpty {
            Section(title) {
                ForEach(shortcuts) { shortcut in
                    LabeledContent(shortcut.label) {
                        Text(shortcut.keys)
                            .font(.body.monospaced())
                            .foregroundStyle(.secondary)
                    }
                }
            }
        }
    }
}
