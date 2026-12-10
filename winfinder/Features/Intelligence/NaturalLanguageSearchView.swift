import SwiftUI

/// Describes a search in plain language, shows the rules the model produced
/// for review and editing, then runs them against the current folder.
struct NaturalLanguageSearchView: View {
    let session: BrowserSession
    @Environment(\.dismiss) private var dismiss

    @State private var query = ""
    @State private var folder: SmartFolder?
    @State private var errorMessage: String?
    @State private var isWorking = false
    @State private var task: Task<Void, Never>?

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Find with Natural Language").font(.headline)
            switch FileIntelligence.availability {
            case .unavailable(let reason):
                IntelligenceUnavailableLabel(reason: reason)
            case .available:
                HStack {
                    TextField(String(localized: "Describe what to find"), text: $query,
                              prompt: Text("Large videos modified this month"))
                        .textFieldStyle(.roundedBorder)
                        .onSubmit(interpret)
                    if isWorking {
                        ProgressView().controlSize(.small)
                        Button(String(localized: "Stop")) { stop() }
                    } else {
                        Button(String(localized: "Interpret"), action: interpret)
                            .disabled(query.trimmingCharacters(in: .whitespaces).isEmpty)
                    }
                }
            }
            if let errorMessage {
                Label(errorMessage, systemImage: "exclamationmark.triangle").foregroundStyle(.secondary)
            }
            if folder != nil {
                rulesForm
            }
            HStack {
                Text("Results come only from searching your files. Review the rules before running them.")
                    .font(.callout).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer()
                Button(String(localized: "Cancel"), role: .cancel) { dismiss() }
                    .keyboardShortcut(.cancelAction)
                if folder != nil {
                    Button(String(localized: "Save as Smart Folder"), action: save)
                        .disabled(!canRun || folder?.name.trimmingCharacters(in: .whitespaces).isEmpty != false)
                    Button(String(localized: "Show Results"), action: showResults)
                        .primaryActionButtonStyle()
                        .disabled(!canRun)
                }
            }
        }
        .padding(16)
        .frame(width: 520)
        .onDisappear { task?.cancel() }
    }

    private var canRun: Bool {
        folder.map { NaturalLanguageSearch.hasRules(NaturalLanguageSearch.sanitized($0)) } ?? false
    }

    @ViewBuilder
    private var rulesForm: some View {
        if let binding = Binding($folder) {
            Form {
                LabeledContent(String(localized: "Search In"),
                               value: (binding.wrappedValue.rootPath as NSString).abbreviatingWithTildeInPath)
                Picker(String(localized: "Items"), selection: binding.kind) {
                    Text("Files and Folders").tag(SmartFolder.ItemKind.any)
                    Text("Files Only").tag(SmartFolder.ItemKind.files)
                    Text("Folders Only").tag(SmartFolder.ItemKind.folders)
                }
                TextField(String(localized: "Name Contains"), text: binding.nameContains)
                TextField(String(localized: "Extensions"), text: binding.extensions, prompt: Text(verbatim: "pdf, docx"))
                TextField(String(localized: "Minimum Size (MB)"), value: binding.minimumSizeMB, format: .number)
                TextField(String(localized: "Modified Within (Days)"), value: binding.modifiedWithinDays, format: .number)
                TextField(String(localized: "Tag"), text: binding.tag)
                TextField(String(localized: "Smart Folder Name"), text: binding.name)
            }
            .formStyle(.grouped)
            .fixedSize(horizontal: false, vertical: true)
            if !canRun {
                Label(String(localized: "Add at least one rule."), systemImage: "exclamationmark.triangle")
                    .foregroundStyle(.secondary)
            }
        }
    }

    private func interpret() {
        let request = query
        guard !request.trimmingCharacters(in: .whitespaces).isEmpty, !isWorking else { return }
        let root = session.model.currentPath
        errorMessage = nil
        isWorking = true
        task = Task {
            do {
                let result = try await NaturalLanguageSearch.interpret(request, rootPath: root)
                if !Task.isCancelled { folder = result }
            } catch is CancellationError {
            } catch {
                if !Task.isCancelled { errorMessage = error.localizedDescription }
            }
            if !Task.isCancelled { isWorking = false }
        }
    }

    private func stop() {
        task?.cancel()
        isWorking = false
    }

    private func showResults() {
        guard let folder else { return }
        dismiss()
        session.model.show(NaturalLanguageSearch.sanitized(folder))
    }

    private func save() {
        guard var folder else { return }
        folder = NaturalLanguageSearch.sanitized(folder)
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
