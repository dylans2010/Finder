import SwiftUI

/// Sorts the loose files of the current folder into subfolders, after showing
/// exactly where each file would go.
struct OrganizeFolderView: View {
    let session: BrowserSession
    @Environment(\.dismiss) private var dismiss
    @State private var scheme = FolderOrganizer.Scheme.kind
    @State private var items: [FileItem] = []

    var body: some View {
        let moves = FolderOrganizer.plan(for: items, scheme: scheme)
        VStack(alignment: .leading, spacing: 12) {
            Text(String(format: String(localized: "Organize “%@”"), FileManager.default.displayName(atPath: session.model.currentPath)))
                .font(.headline)
            Picker(String(localized: "Group Files"), selection: $scheme) {
                Text("By Kind").tag(FolderOrganizer.Scheme.kind)
                Text("By Month Modified").tag(FolderOrganizer.Scheme.month)
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            if moves.isEmpty {
                ContentUnavailableView(String(localized: "No Files to Organize"), systemImage: "folder",
                                       description: Text("This folder has no loose files. Folders are left where they are."))
                    .frame(height: 260)
            } else {
                Table(moves) {
                    TableColumn(String(localized: "File")) { Text($0.source.lastPathComponent) }
                    TableColumn(String(localized: "Moves Into")) { move in
                        Label(move.folderName, systemImage: "folder")
                    }
                }
                .frame(height: 260)
            }
            HStack {
                Text("Folders are created as needed. Nothing is overwritten.").font(.callout).foregroundStyle(.secondary)
                Spacer()
                Button(String(localized: "Cancel"), role: .cancel) { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Button(String(format: String(localized: "Move %lld Files"), Int64(moves.count))) {
                    session.model.organize(moves)
                    dismiss()
                }
                .primaryActionButtonStyle()
                .disabled(moves.isEmpty)
            }
        }
        .padding(16)
        .frame(width: 560)
        // A snapshot, so the plan shown is the plan applied.
        .onAppear { items = session.model.items }
    }
}

/// Compares the current folder with another one the user chooses. Read-only.
struct CompareFoldersView: View {
    let session: BrowserSession
    @Environment(\.dismiss) private var dismiss
    @State private var other: URL?
    @State private var result: FolderComparison.Result?
    @State private var isComparing = false
    @State private var task: Task<Void, Never>?

    var body: some View {
        let first = session.model.currentURL
        VStack(alignment: .leading, spacing: 12) {
            Text("Compare Folders").font(.headline)
            LabeledContent(String(localized: "This Folder"), value: (first.path as NSString).abbreviatingWithTildeInPath)
            LabeledContent(String(localized: "Other Folder")) {
                HStack {
                    Text(other.map { ($0.path as NSString).abbreviatingWithTildeInPath } ?? "—").foregroundStyle(.secondary)
                    Button(String(localized: "Choose…"), action: choose)
                }
            }
            Group {
                if isComparing {
                    ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
                } else if let result, let other {
                    List {
                        section(String(format: String(localized: "Only in %@"), first.lastPathComponent), result.onlyInFirst)
                        section(String(format: String(localized: "Only in %@"), other.lastPathComponent), result.onlyInSecond)
                        section(String(localized: "Different Contents"), result.different)
                        Section {
                            Text(String(format: String(localized: "%lld identical files"), Int64(result.identicalCount)))
                                .foregroundStyle(.secondary)
                        }
                    }
                    .listStyle(.inset)
                } else {
                    ContentUnavailableView(String(localized: "Choose a Folder to Compare"), systemImage: "folder.badge.questionmark")
                }
            }
            .frame(height: 280)
            HStack {
                Spacer()
                Button(String(localized: "Close")) { dismiss() }
                    .keyboardShortcut(.cancelAction)
            }
        }
        .padding(16)
        .frame(width: 560)
        .onDisappear { task?.cancel() }
    }

    @ViewBuilder
    private func section(_ title: String, _ paths: [String]) -> some View {
        if !paths.isEmpty {
            Section("\(title) (\(paths.count))") {
                ForEach(paths, id: \.self) { Text($0).lineLimit(1).truncationMode(.middle).textSelection(.enabled) }
            }
        }
    }

    private func choose() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.directoryURL = session.model.currentURL.deletingLastPathComponent()
        guard panel.runModal() == .OK, let url = panel.url else { return }
        other = url
        result = nil
        isComparing = true
        task?.cancel()
        let first = session.model.currentURL
        task = Task {
            let comparison = await FolderComparison.compare(first, url)
            guard !Task.isCancelled else { return }
            result = comparison
            isComparing = false
        }
    }
}
