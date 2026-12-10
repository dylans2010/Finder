import SwiftUI

/// Renames the selected items together, with a live preview of every new name.
struct BatchRenameView: View {
    let session: BrowserSession
    @Environment(\.dismiss) private var dismiss

    private enum Mode: String, CaseIterable, Identifiable {
        case replace, sequence, changeCase
        var id: String { rawValue }
        var title: String {
            switch self {
            case .replace: String(localized: "Replace Text")
            case .sequence: String(localized: "Name and Number")
            case .changeCase: String(localized: "Change Case")
            }
        }
    }

    @State private var mode = Mode.replace
    @State private var find = ""
    @State private var replacement = ""
    @State private var base = ""
    @State private var start = 1
    @State private var digits = 2
    @State private var letterCase = BatchRename.LetterCase.lower
    @State private var urls: [URL] = []

    private var rule: BatchRename.Rule {
        switch mode {
        case .replace: .replace(find: find, with: replacement)
        case .sequence: .sequence(base: base, start: start, digits: digits)
        case .changeCase: .changeCase(letterCase)
        }
    }

    var body: some View {
        let changes = BatchRename.plan(for: urls, rule: rule)
        let canApply = changes.contains { !$0.isUnchanged } && changes.allSatisfy { $0.problem == nil || $0.isUnchanged }
        VStack(alignment: .leading, spacing: 12) {
            Text(String(format: String(localized: "Rename %lld Items"), Int64(urls.count)))
                .font(.headline)
            Form {
                Picker(String(localized: "Method"), selection: $mode) {
                    ForEach(Mode.allCases) { Text($0.title).tag($0) }
                }
                switch mode {
                case .replace:
                    TextField(String(localized: "Find"), text: $find)
                    TextField(String(localized: "Replace With"), text: $replacement)
                case .sequence:
                    TextField(String(localized: "Name"), text: $base)
                    Stepper(String(format: String(localized: "Start at %lld"), Int64(start)), value: $start, in: 0...99999)
                    Stepper(String(format: String(localized: "Digits: %lld"), Int64(digits)), value: $digits, in: 1...6)
                case .changeCase:
                    Picker(String(localized: "Case"), selection: $letterCase) {
                        Text("lowercase").tag(BatchRename.LetterCase.lower)
                        Text("UPPERCASE").tag(BatchRename.LetterCase.upper)
                        Text("Title Case").tag(BatchRename.LetterCase.title)
                    }
                }
            }
            Table(changes) {
                TableColumn(String(localized: "Current Name")) { Text($0.url.lastPathComponent) }
                TableColumn(String(localized: "New Name")) { change in
                    if let problem = change.problem, !change.isUnchanged {
                        Label(problem, systemImage: "exclamationmark.triangle").foregroundStyle(.red)
                    } else {
                        Text(change.newName).foregroundStyle(change.isUnchanged ? .secondary : .primary)
                    }
                }
            }
            .frame(height: 220)
            HStack {
                Text("File extensions are kept.").foregroundStyle(.secondary).font(.callout)
                Spacer()
                Button(String(localized: "Cancel"), role: .cancel) { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Button(String(localized: "Rename")) {
                    session.model.applyBatchRename(changes)
                    dismiss()
                }
                .primaryActionButtonStyle()
                .disabled(!canApply)
            }
        }
        .padding(16)
        .frame(width: 560)
        // Fixed when the sheet opens, so the order cannot shift under the preview.
        .onAppear { urls = session.selectedItems.map(\.url) }
    }
}

/// Edits the Finder tags of the selected items.
struct TagsEditorView: View {
    let session: BrowserSession
    @Environment(\.dismiss) private var dismiss
    @State private var text = ""
    @State private var urls: [URL] = []

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Tags").font(.headline)
            TextField(String(localized: "Tags"), text: $text, prompt: Text("Work, Important"))
                .textFieldStyle(.roundedBorder)
                .onSubmit(save)
            Text("Separate tags with commas. These are the same tags Finder shows. Leave empty to remove all tags.")
                .font(.callout)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            HStack {
                Spacer()
                Button(String(localized: "Cancel"), role: .cancel) { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Button(String(localized: "Save"), action: save)
                    .primaryActionButtonStyle()
            }
        }
        .padding(16)
        .frame(width: 380)
        .onAppear {
            urls = session.selectedItems.map(\.url)
            // Start from the tags every selected item shares.
            let shared = urls.map { Set(FileTags.tags(of: $0)) }.reduce(nil as Set<String>?) { $0?.intersection($1) ?? $1 } ?? []
            text = shared.sorted().joined(separator: ", ")
        }
    }

    private func save() {
        let tags = FileTags.parse(text)
        for url in urls {
            do { try FileTags.setTags(tags, on: url) }
            catch { session.model.reportError(error, path: url.path) }
        }
        dismiss()
    }
}
