import SwiftUI

/// The Go to Folder sheet: type or paste a path, with live folder suggestions.
/// Return goes there; Command-Return opens it in a new tab; Tab completes.
struct GoToFolderView: View {
    let session: BrowserSession
    @Environment(RecentLocations.self) private var recents
    @Environment(VolumeMonitor.self) private var volumes
    @Environment(\.dismiss) private var dismiss

    @State private var text = ""
    @State private var suggestions: [String] = []
    @State private var selection: String?
    @FocusState private var isFieldFocused: Bool

    private var basePath: String { session.model.currentPath }

    /// The folder the current text refers to, if it exists.
    private var resolvedFolder: String? {
        guard let path = PathResolver.resolve(text, relativeTo: basePath),
              DirectoryLister.isDirectory(atPath: path) else { return nil }
        return path
    }

    private var places: [String] {
        var seen = Set<String>()
        return (session.favorites.paths + recents.existingPaths + volumes.volumes.map(\.url.path))
            .filter { seen.insert($0).inserted }
    }

    var body: some View {
        let isEmpty = text.trimmingCharacters(in: .whitespaces).isEmpty
        let rows = isEmpty ? places : suggestions
        VStack(alignment: .leading, spacing: 10) {
            Text("Go to Folder")
                .font(.headline)
            TextField(String(localized: "Path"), text: $text, prompt: Text(verbatim: "~/Documents"))
                .textFieldStyle(.roundedBorder)
                .focused($isFieldFocused)
                .onSubmit { go(inNewTab: false) }
                .onKeyPress(.tab) {
                    guard let completion = selection ?? rows.first else { return .ignored }
                    text = (completion as NSString).abbreviatingWithTildeInPath + "/"
                    return .handled
                }
                .onKeyPress(.downArrow) { moveSelection(1, in: rows) }
                .onKeyPress(.upArrow) { moveSelection(-1, in: rows) }

            List(rows, id: \.self, selection: $selection) { path in
                Label {
                    Text((path as NSString).abbreviatingWithTildeInPath).lineLimit(1).truncationMode(.head)
                } icon: {
                    Image(systemName: "folder").foregroundStyle(.secondary)
                }
            }
            .listStyle(.inset)
            .frame(height: 180)
            .onChange(of: selection) { _, path in
                if let path { text = (path as NSString).abbreviatingWithTildeInPath }
            }

            HStack {
                if !isEmpty, resolvedFolder == nil {
                    Label(String(localized: "No folder at this path"), systemImage: "exclamationmark.circle")
                        .foregroundStyle(.secondary)
                        .font(.callout)
                }
                Spacer()
                Button(String(localized: "Cancel"), role: .cancel) { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Button(String(localized: "Open in New Tab")) { go(inNewTab: true) }
                    .keyboardShortcut(.return, modifiers: .command)
                    .disabled(resolvedFolder == nil)
                Button(String(localized: "Go")) { go(inNewTab: false) }
                    .primaryActionButtonStyle()
                    .disabled(resolvedFolder == nil)
            }
        }
        .padding(16)
        .frame(width: 460)
        .onAppear { isFieldFocused = true }
        .task(id: text) {
            suggestions = await PathResolver.suggestions(for: text, relativeTo: basePath)
        }
    }

    private func moveSelection(_ offset: Int, in rows: [String]) -> KeyPress.Result {
        guard !rows.isEmpty else { return .ignored }
        let current = selection.flatMap(rows.firstIndex(of:)) ?? (offset > 0 ? -1 : rows.count)
        selection = rows[min(max(current + offset, 0), rows.count - 1)]
        return .handled
    }

    private func go(inNewTab: Bool) {
        guard let path = resolvedFolder else {
            NSSound.beep()
            return
        }
        dismiss()
        if inNewTab { session.openNewTab(at: path) } else { session.model.navigate(to: path) }
    }
}
