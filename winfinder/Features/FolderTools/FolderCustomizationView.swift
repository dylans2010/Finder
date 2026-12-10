import SwiftUI

/// Edits how Win Finder presents one folder: name, symbol, color, description and
/// the sort and view applied when a window opens it. Nothing on disk changes.
struct FolderCustomizationView: View {
    let session: BrowserSession
    let folder: URL
    @Environment(\.dismiss) private var dismiss
    @State private var draft = FolderCustomization()
    @State private var cleanUpMessage: String?
    @State private var isSaving = false

    private var store: FolderCustomizationStore { session.folderCustomizations }
    private var folderName: String { FileManager.default.displayName(atPath: folder.path) }
    private let symbolColumns = Array(repeating: GridItem(.fixed(28), spacing: 4), count: 11)

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(String(format: String(localized: "Customize “%@”"), folderName))
                .font(.headline)
            Label("These settings change only how Win Finder shows this folder. The folder on disk is not renamed or modified.",
                  systemImage: "info.circle")
                .font(.callout)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            preview
            Form {
                TextField(String(localized: "Display Name"), text: binding(\.displayName), prompt: Text(folderName))
                TextField(String(localized: "Description"), text: binding(\.details), prompt: Text("Shown under the window title"),
                          axis: .vertical)
                    .lineLimit(1...3)
                LabeledContent(String(localized: "Symbol")) { symbolPicker }
                Picker(String(localized: "Color"), selection: $draft.color) {
                    Text("Default").tag(FolderColor?.none)
                    Divider()
                    ForEach(FolderColor.allCases, id: \.self) { color in
                        Label {
                            Text(color.title)
                        } icon: {
                            Image(systemName: "circle.fill").foregroundStyle(color.color)
                        }
                        .tag(FolderColor?.some(color))
                    }
                }
                Picker(String(localized: "Sort By"), selection: $draft.sortKey) {
                    Text("Don’t Change").tag(String?.none)
                    Divider()
                    ForEach(FileSort.Key.allCases, id: \.self) { key in
                        Text(key.folderToolsTitle).tag(String?.some(key.rawValue))
                    }
                }
                if draft.sortKey != nil {
                    Picker(String(localized: "Order"), selection: $draft.sortAscending) {
                        Text("Ascending").tag(true)
                        Text("Descending").tag(false)
                    }
                }
                Picker(String(localized: "View"), selection: $draft.viewMode) {
                    Text("Don’t Change").tag(String?.none)
                    Divider()
                    ForEach(BrowserViewMode.allCases) { mode in
                        Text(mode.title).tag(String?.some(mode.rawValue))
                    }
                }
            }
            .formStyle(.grouped)
            .frame(height: 360)
            HStack {
                Button(String(localized: "Reset to Default")) {
                    Task {
                        await store.reset(folder.path)
                        dismiss()
                    }
                }
                .disabled(store.customization(for: folder.path) == nil && draft.normalized.isEmpty)
                Button(String(localized: "Clean Up")) { cleanUp() }
                    .help(String(localized: "Forget customizations of folders that no longer exist."))
                if let cleanUpMessage {
                    Text(cleanUpMessage).font(.callout).foregroundStyle(.secondary)
                }
                Spacer()
                Button(String(localized: "Cancel"), role: .cancel) { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Button(String(localized: "Save")) { save() }
                    .primaryActionButtonStyle()
                    .keyboardShortcut(.defaultAction)
                    .disabled(isSaving)
            }
        }
        .padding(16)
        .frame(width: 560)
        .onAppear { draft = store.customization(for: folder.path) ?? FolderCustomization() }
    }

    /// How the folder will look in the sidebar and the window title.
    private var preview: some View {
        let shown = draft.normalized
        return HStack(spacing: 16) {
            Label {
                Text(shown.displayName ?? folderName)
            } icon: {
                Image(systemName: shown.symbol ?? "folder")
                    .symbolRenderingMode(.monochrome)
                    .foregroundStyle(shown.color.map { AnyShapeStyle($0.color) } ?? AnyShapeStyle(.secondary))
            }
            .frame(width: 180, alignment: .leading)
            .padding(.vertical, 4)
            .padding(.horizontal, 8)
            .background(.quaternary, in: RoundedRectangle(cornerRadius: 6))
            VStack(alignment: .leading, spacing: 1) {
                Text(shown.displayName ?? folderName).font(.headline)
                if let details = shown.details {
                    Text(details).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                }
            }
            Spacer()
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel(String(localized: "Preview"))
    }

    private var symbolPicker: some View {
        LazyVGrid(columns: symbolColumns, alignment: .leading, spacing: 4) {
            ForEach(FolderCustomization.symbols, id: \.self) { symbol in
                let isSelected = (draft.symbol ?? "folder") == symbol
                Button {
                    draft.symbol = symbol == "folder" ? nil : symbol
                } label: {
                    Image(systemName: symbol)
                        .frame(width: 24, height: 22)
                        .foregroundStyle(isSelected ? AnyShapeStyle(.white) : AnyShapeStyle(.primary))
                        .background(isSelected ? AnyShapeStyle(.tint) : AnyShapeStyle(.clear), in: RoundedRectangle(cornerRadius: 4))
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help(symbol)
                .accessibilityLabel(symbol)
                .accessibilityAddTraits(isSelected ? .isSelected : [])
            }
        }
    }

    private func binding(_ keyPath: WritableKeyPath<FolderCustomization, String?>) -> Binding<String> {
        Binding(get: { draft[keyPath: keyPath] ?? "" }, set: { draft[keyPath: keyPath] = $0 })
    }

    private func save() {
        isSaving = true
        let draft = draft
        Task {
            do {
                try await store.save(draft, for: folder)
                if folder.standardizedFileURL.path == session.model.currentURL.standardizedFileURL.path {
                    session.applyFolderCustomization(for: session.model.currentPath)
                }
                dismiss()
            } catch {
                session.model.reportError(error, path: folder.path)
                isSaving = false
            }
        }
    }

    private func cleanUp() {
        Task {
            let removed = await store.cleanUp()
            cleanUpMessage = removed == 0
                ? String(localized: "Nothing to clean up.")
                : String(format: String(localized: "Removed %lld."), Int64(removed))
        }
    }
}
