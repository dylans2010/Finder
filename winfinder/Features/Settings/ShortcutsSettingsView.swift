import SwiftUI

/// Read-only, searchable list of every command and file-list key.
struct ShortcutsSettingsView: View {
    @State private var query = ""
    @State private var showsOnlyAssigned = true

    private let entries = ShortcutCatalog.all
    private let conflicts = ShortcutCatalog.conflicts()

    private var visible: [ShortcutCatalog.Entry] {
        ShortcutCatalog.filter(showsOnlyAssigned ? entries.filter { $0.keys != nil } : entries, query: query)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                TextField(String(localized: "Search"), text: $query, prompt: Text("Search Commands or Keys"))
                    .textFieldStyle(.roundedBorder)
                Toggle(String(localized: "Only Commands with Shortcuts"), isOn: $showsOnlyAssigned)
                    .toggleStyle(.checkbox)
            }
            Table(visible) {
                TableColumn(String(localized: "Command"), value: \.title)
                TableColumn(String(localized: "Category"), value: \.category)
                    .width(min: 80, ideal: 100, max: 140)
                TableColumn(String(localized: "Shortcut")) { entry in
                    HStack(spacing: 4) {
                        Text(entry.keys ?? "—")
                            .font(.body.monospaced())
                            .foregroundStyle(entry.keys == nil ? .tertiary : .secondary)
                        if let keys = entry.keys, conflicts[keys] != nil {
                            Image(systemName: "exclamationmark.triangle.fill")
                                .foregroundStyle(.orange)
                                .help(String(localized: "Another command uses this shortcut."))
                        }
                    }
                }
                .width(min: 80, ideal: 100, max: 140)
            }
            .frame(height: 360)
            if conflicts.isEmpty {
                Label(String(localized: "No conflicting shortcuts"), systemImage: "checkmark.circle")
                    .foregroundStyle(.secondary)
            } else {
                Label(String(format: String(localized: "%lld conflicting shortcuts"), conflicts.count),
                      systemImage: "exclamationmark.triangle.fill")
                    .foregroundStyle(.orange)
            }
            Text("Shortcuts are fixed in this version and cannot be changed.")
                .font(.callout)
                .foregroundStyle(.secondary)
        }
        .padding()
    }
}
