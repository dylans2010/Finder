import SwiftUI

/// Keyboard-driven list of every registered command that is enabled right now
/// for this window. Type to filter; Return runs the highlighted command.
struct CommandPaletteView: View {
    let session: BrowserSession
    @Environment(\.dismiss) private var dismiss

    @State private var query = ""
    @State private var selection: String?
    @FocusState private var isFieldFocused: Bool

    /// Enabled commands matching the query; recently used ones first when it is empty.
    private var results: [AppCommand] {
        let enabled = CommandRegistry.all.filter { $0.id != "tools.commandPalette" && $0.isEnabled(session) }
        let text = query.trimmingCharacters(in: .whitespaces)
        guard !text.isEmpty else {
            let recent = CommandRegistry.recentIDs
            let rank = Dictionary(recent.enumerated().map { ($1, $0) }, uniquingKeysWith: { first, _ in first })
            return enabled.enumerated().sorted {
                (rank[$0.element.id] ?? recent.count, $0.offset) < (rank[$1.element.id] ?? recent.count, $1.offset)
            }.map(\.element)
        }
        return enabled.filter { $0.title.localizedCaseInsensitiveContains(text) || $0.category.title.localizedCaseInsensitiveContains(text) }
    }

    var body: some View {
        let results = results
        VStack(spacing: 8) {
            TextField(String(localized: "Search Commands"), text: $query)
                .textFieldStyle(.roundedBorder)
                .focused($isFieldFocused)
                .onSubmit { run(selection.flatMap(CommandRegistry.command) ?? results.first) }
                .onKeyPress(.downArrow) { move(1, in: results) }
                .onKeyPress(.upArrow) { move(-1, in: results) }

            List(results, selection: $selection) { command in
                HStack {
                    Label(command.title, systemImage: command.symbol)
                    Spacer()
                    Text(command.category.title).foregroundStyle(.tertiary)
                    if let shortcut = command.shortcutDescription {
                        Text(shortcut).font(.callout.monospaced()).foregroundStyle(.secondary)
                    }
                }
                .tag(command.id)
            }
            .listStyle(.inset)
            .frame(height: 280)
            .contextMenu(forSelectionType: String.self) { _ in } primaryAction: { ids in
                run(ids.first.flatMap(CommandRegistry.command))
            }

            HStack {
                Spacer()
                Button(String(localized: "Cancel"), role: .cancel) { dismiss() }
                    .keyboardShortcut(.cancelAction)
            }
        }
        .padding(14)
        .frame(width: 480)
        .onAppear { isFieldFocused = true }
        .onChange(of: query) { _, _ in selection = nil }
    }

    private func move(_ offset: Int, in results: [AppCommand]) -> KeyPress.Result {
        guard !results.isEmpty else { return .ignored }
        let ids = results.map(\.id)
        let current = selection.flatMap(ids.firstIndex(of:)) ?? (offset > 0 ? -1 : ids.count)
        selection = ids[min(max(current + offset, 0), ids.count - 1)]
        return .handled
    }

    private func run(_ command: AppCommand?) {
        guard let command else { return }
        dismiss()
        CommandRegistry.run(command, in: session)
    }
}
