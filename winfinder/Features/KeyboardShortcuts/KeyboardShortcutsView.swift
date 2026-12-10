import SwiftUI

/// Reference list of the app's keyboard shortcuts (Help ▸ Keyboard Shortcuts).
struct KeyboardShortcutsView: View {
    private struct Shortcut: Identifiable {
        let label: String
        let keys: String
        var id: String { label }
    }

    private struct Group: Identifiable {
        let title: String
        let shortcuts: [Shortcut]
        var id: String { title }
    }

    private let groups = [
        Group(title: String(localized: "Navigation"), shortcuts: [
            Shortcut(label: String(localized: "Back"), keys: "⌥←"),
            Shortcut(label: String(localized: "Forward"), keys: "⌥→"),
            Shortcut(label: String(localized: "Enclosing Folder"), keys: "⌘↑"),
            Shortcut(label: String(localized: "Edit Path"), keys: "⌘L"),
            Shortcut(label: String(localized: "Find"), keys: "⌘F"),
            Shortcut(label: String(localized: "Refresh"), keys: "⌘R"),
        ]),
        Group(title: String(localized: "Files and Folders"), shortcuts: [
            Shortcut(label: String(localized: "New Window"), keys: "⌘N"),
            Shortcut(label: String(localized: "New Folder"), keys: "⇧⌘N"),
            Shortcut(label: String(localized: "New File"), keys: "⇧⌘F"),
            Shortcut(label: String(localized: "Open"), keys: "↩"),
            Shortcut(label: String(localized: "Rename"), keys: "F2"),
            Shortcut(label: String(localized: "Delete"), keys: "⌫"),
            Shortcut(label: String(localized: "Delete Permanently"), keys: "⇧⌫"),
        ]),
        Group(title: String(localized: "General"), shortcuts: [
            Shortcut(label: String(localized: "Copy"), keys: "⌘C"),
            Shortcut(label: String(localized: "Cut"), keys: "⌘X"),
            Shortcut(label: String(localized: "Paste"), keys: "⌘V"),
            Shortcut(label: String(localized: "Settings"), keys: "⌘,"),
            Shortcut(label: String(localized: "Manage Extensions…"), keys: "⇧⌘E"),
        ]),
    ]

    var body: some View {
        Form {
            ForEach(groups) { group in
                Section(group.title) {
                    ForEach(group.shortcuts) { shortcut in
                        LabeledContent(shortcut.label) {
                            Text(shortcut.keys)
                                .font(.body.monospaced())
                                .foregroundStyle(.secondary)
                        }
                    }
                }
            }
        }
        .formStyle(.grouped)
        .frame(width: 380)
        .fixedSize(horizontal: false, vertical: true)
    }
}
