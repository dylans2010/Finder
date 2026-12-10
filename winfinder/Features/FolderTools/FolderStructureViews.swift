import SwiftUI

/// An indented, read-only preview of a folder tree.
private struct FolderTreePreview: View {
    let nodes: [FolderStructure.Node]
    private static let lineLimit = 500

    var body: some View {
        let lines = FolderStructure.lines(for: nodes)
        List {
            ForEach(Array(lines.prefix(Self.lineLimit).enumerated()), id: \.offset) { _, line in
                Label(line.name, systemImage: "folder")
                    .padding(.leading, CGFloat(line.depth) * 16)
                    .lineLimit(1)
            }
            if lines.count > Self.lineLimit {
                Text(String(format: String(localized: "and %lld more"), Int64(lines.count - Self.lineLimit)))
                    .foregroundStyle(.secondary)
            }
        }
        .listStyle(.bordered)
    }
}

private func reportCreation(_ result: FolderStructure.CreationResult, to model: FileExplorerModel) {
    result.failures.forEach(model.report)
    model.reload()
}

/// Recreates the subfolders of a folder, without any files, in another folder.
struct CopyFolderStructureView: View {
    let session: BrowserSession
    let source: URL
    @Environment(\.dismiss) private var dismiss
    @State private var tree: [FolderStructure.Node]?
    @State private var destination: URL?
    @State private var includesSourceFolder = true
    @State private var task: Task<Void, Never>?
    @State private var isCreating = false

    private var sourceName: String { FileManager.default.displayName(atPath: source.path) }

    private var nodes: [FolderStructure.Node] {
        guard let tree else { return [] }
        return includesSourceFolder ? [FolderStructure.Node(name: source.lastPathComponent, children: tree)] : tree
    }

    private var folderCount: Int { nodes.reduce(0) { $0 + $1.count } }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(String(format: String(localized: "Copy Structure of “%@”"), sourceName))
                .font(.headline)
            Text("Only folders are created. Files are not copied, and folders that already exist are reused.")
                .font(.callout)
                .foregroundStyle(.secondary)
            Group {
                if tree != nil {
                    FolderTreePreview(nodes: nodes)
                } else {
                    VStack(spacing: 8) {
                        ProgressView()
                        Text("Reading folders…").foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
            .frame(height: 260)
            Toggle(String(format: String(localized: "Include “%@” itself"), sourceName), isOn: $includesSourceFolder)
            HStack {
                Text("Destination:")
                Text(destination.map { ($0.path as NSString).abbreviatingWithTildeInPath } ?? String(localized: "None"))
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .foregroundStyle(destination == nil ? .secondary : .primary)
                Spacer()
                Button(String(localized: "Choose…")) { chooseDestination() }
            }
            HStack {
                if tree != nil {
                    Text(String(format: String(localized: "%lld folders"), Int64(folderCount))).foregroundStyle(.secondary)
                }
                Spacer()
                Button(String(localized: "Cancel"), role: .cancel) { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Button(String(localized: "Create Folders")) { create() }
                    .primaryActionButtonStyle()
                    .keyboardShortcut(.defaultAction)
                    .disabled(destination == nil || folderCount == 0 || isCreating)
            }
        }
        .padding(16)
        .frame(width: 520)
        .onAppear {
            let source = source
            task = Task {
                let result = await FolderStructure.subfolders(of: source)
                if !Task.isCancelled { tree = result ?? [] }
            }
        }
        .onDisappear { task?.cancel() }
    }

    private func chooseDestination() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        panel.prompt = String(localized: "Choose")
        panel.message = String(localized: "Choose where to create the folders.")
        panel.directoryURL = source.deletingLastPathComponent()
        if panel.runModal() == .OK { destination = panel.url }
    }

    private func create() {
        guard let destination else { return }
        isCreating = true
        let nodes = nodes
        let model = session.model
        Task {
            let result = await FolderStructure.create(nodes, in: destination)
            reportCreation(result, to: model)
            dismiss()
        }
    }
}

/// Creates folders from an indented outline the user types.
struct CreateFolderStructureView: View {
    let session: BrowserSession
    let base: URL
    @Environment(\.dismiss) private var dismiss
    @State private var text = ""
    @State private var isCreating = false

    var body: some View {
        let outline = FolderStructure.parse(text)
        VStack(alignment: .leading, spacing: 12) {
            Text(String(format: String(localized: "Create Folders in “%@”"), FileManager.default.displayName(atPath: base.path)))
                .font(.headline)
            Text("Type one folder name per line. Indent with a tab or two spaces to put a folder inside the one above. Existing folders are reused; nothing is overwritten.")
                .font(.callout)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            HStack(alignment: .top, spacing: 12) {
                TextEditor(text: $text)
                    .font(.body.monospaced())
                    .autocorrectionDisabled()
                    .border(.separator)
                    .accessibilityLabel(String(localized: "Outline"))
                FolderTreePreview(nodes: outline.nodes)
            }
            .frame(height: 260)
            if !outline.problems.isEmpty {
                VStack(alignment: .leading, spacing: 2) {
                    ForEach(Array(outline.problems.prefix(4).enumerated()), id: \.offset) { _, problem in
                        Label(String(format: String(localized: "Line %lld: %@"), Int64(problem.line), problem.message),
                              systemImage: "exclamationmark.triangle")
                            .foregroundStyle(.red)
                    }
                }
                .font(.callout)
            }
            HStack {
                Text(String(format: String(localized: "%lld folders"), Int64(outline.folderCount))).foregroundStyle(.secondary)
                Spacer()
                Button(String(localized: "Cancel"), role: .cancel) { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Button(String(localized: "Create Folders")) { create(outline) }
                    .primaryActionButtonStyle()
                    .disabled(outline.folderCount == 0 || !outline.problems.isEmpty || isCreating)
            }
        }
        .padding(16)
        .frame(width: 620)
    }

    private func create(_ outline: FolderStructure.Outline) {
        isCreating = true
        let base = base
        let model = session.model
        Task {
            let result = await FolderStructure.create(outline.nodes, in: base)
            reportCreation(result, to: model)
            dismiss()
        }
    }
}
