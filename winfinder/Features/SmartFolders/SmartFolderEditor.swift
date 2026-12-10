import SwiftUI

/// Creates or edits a smart folder's rules.
struct SmartFolderEditor: View {
    let session: BrowserSession
    @State var folder: SmartFolder
    @Environment(\.dismiss) private var dismiss
    @State private var errorMessage: String?

    var body: some View {
        Form {
            Section {
                TextField(String(localized: "Name"), text: $folder.name)
                LabeledContent(String(localized: "Search In")) {
                    HStack {
                        Text((folder.rootPath as NSString).abbreviatingWithTildeInPath)
                            .foregroundStyle(.secondary).lineLimit(1).truncationMode(.head)
                        Button(String(localized: "Choose…"), action: chooseRoot)
                    }
                }
            }
            Section {
                Picker(String(localized: "Items"), selection: $folder.kind) {
                    Text("Files and Folders").tag(SmartFolder.ItemKind.any)
                    Text("Files Only").tag(SmartFolder.ItemKind.files)
                    Text("Folders Only").tag(SmartFolder.ItemKind.folders)
                }
                TextField(String(localized: "Name Contains"), text: $folder.nameContains)
                TextField(String(localized: "Extensions"), text: $folder.extensions, prompt: Text(verbatim: "pdf, docx"))
                Picker(String(localized: "Minimum Size"), selection: $folder.minimumSizeMB) {
                    Text("Any Size").tag(0)
                    ForEach([1, 10, 100, 1024], id: \.self) { megabytes in
                        Text(verbatim: megabytes >= 1024 ? "1 GB" : "\(megabytes) MB").tag(megabytes)
                    }
                }
                Picker(String(localized: "Modified"), selection: $folder.modifiedWithinDays) {
                    Text("Any Time").tag(0)
                    Text("Today").tag(1)
                    Text("Last 7 Days").tag(7)
                    Text("Last 30 Days").tag(30)
                    Text("Last Year").tag(365)
                }
                TextField(String(localized: "Tag"), text: $folder.tag)
                Toggle(String(localized: "Include Hidden Items"), isOn: $folder.includeHidden)
            } header: {
                Text("Show Items That Match All of These")
            } footer: {
                if let errorMessage {
                    Label(errorMessage, systemImage: "exclamationmark.triangle").foregroundStyle(.red)
                } else {
                    Text("A smart folder lists matching items where they are. It never moves or copies them.")
                }
            }
        }
        .formStyle(.grouped)
        .frame(width: 480)
        .fixedSize(horizontal: false, vertical: true)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button(String(localized: "Cancel")) { dismiss() }
            }
            ToolbarItem(placement: .confirmationAction) {
                Button(String(localized: "Save"), action: save)
                    .disabled(folder.name.trimmingCharacters(in: .whitespaces).isEmpty)
            }
        }
    }

    private func chooseRoot() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.directoryURL = URL(fileURLWithPath: folder.rootPath)
        if panel.runModal() == .OK, let url = panel.url { folder.rootPath = url.path }
    }

    private func save() {
        folder.name = folder.name.trimmingCharacters(in: .whitespaces)
        do {
            try session.smartFolders.save(folder)
            dismiss()
            session.model.show(folder)
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}

/// The fields of the Rename Tab alert.
struct RenameTabFields: View {
    let session: BrowserSession
    @State private var name = ""

    var body: some View {
        TextField(String(localized: "Tab Name"), text: $name)
            .onAppear { name = session.customTabTitle ?? "" }
        Button(String(localized: "Rename")) {
            let trimmed = name.trimmingCharacters(in: .whitespaces)
            session.customTabTitle = trimmed.isEmpty ? nil : trimmed
        }
        Button(String(localized: "Cancel"), role: .cancel) {}
    }
}
