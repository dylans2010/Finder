import SwiftUI
import UniformTypeIdentifiers

/// What a Get Info window describes: one item, or several summarized together.
struct InfoTarget: Codable, Hashable {
    var urls: [URL]
}

/// The content of a Get Info window.
struct GetInfoView: View {
    let target: InfoTarget
    /// The item's current location; it changes if the item is renamed here.
    @State private var renamedURL: URL?

    var body: some View {
        Form {
            if target.urls.count == 1, let original = target.urls.first {
                let url = renamedURL ?? original
                RenameSection(url: url) { renamedURL = $0 }
                OpenWithSection(url: url)
                FileInfoSections(url: url, showsCopyInformation: true)
            } else {
                MultipleItemsSummary(urls: target.urls)
            }
        }
        .formStyle(.grouped)
        .frame(width: 340)
        .frame(minHeight: 420)
        .navigationTitle(title)
    }

    private var title: String {
        if target.urls.count == 1, let url = renamedURL ?? target.urls.first {
            return String(format: String(localized: "%@ Info"), FileManager.default.displayName(atPath: url.path))
        }
        return String(format: String(localized: "%lld items"), Int64(target.urls.count))
    }
}

/// Renames the item in place. An existing item is never replaced.
private struct RenameSection: View {
    let url: URL
    let onRename: (URL) -> Void
    @State private var name = ""
    @State private var errorMessage: String?

    var body: some View {
        Section {
            TextField(String(localized: "Name"), text: $name)
                .onSubmit(rename)
            if let errorMessage {
                Label(errorMessage, systemImage: "exclamationmark.triangle").foregroundStyle(.red)
            }
        } footer: {
            Text("Press Return to rename.")
        }
        .onAppear { name = url.lastPathComponent }
        .onChange(of: url) { _, url in name = url.lastPathComponent }
    }

    private func rename() {
        let newName = name.trimmingCharacters(in: .whitespaces)
        guard newName != url.lastPathComponent else { return }
        do {
            try FileOperationError.validate(fileName: newName)
            let destination = url.deletingLastPathComponent().appendingPathComponent(newName)
            try FileManager.default.moveItem(at: url, to: destination)
            errorMessage = nil
            onRename(destination)
        } catch {
            errorMessage = error.localizedDescription
            name = url.lastPathComponent
        }
    }
}

/// Shows which application opens the item and lets the user change the default
/// for every file of the same type, through the system's own setting.
private struct OpenWithSection: View {
    let url: URL
    @State private var defaultApplication: URL?
    @State private var candidates: [URL] = []
    @State private var contentType: UTType?
    @State private var errorMessage: String?

    var body: some View {
        if !candidates.isEmpty, let contentType {
            Section {
                Picker(String(localized: "Open With"), selection: Binding(
                    get: { defaultApplication },
                    set: { application in if let application { setDefault(application, for: contentType) } }
                )) {
                    ForEach(candidates, id: \.self) { application in
                        Text(FileManager.default.displayName(atPath: application.path)).tag(Optional(application))
                    }
                }
                if let errorMessage {
                    Label(errorMessage, systemImage: "exclamationmark.triangle").foregroundStyle(.red)
                }
            } footer: {
                Text(String(format: String(localized: "Changes the default application for all “%@” files."),
                            contentType.localizedDescription ?? contentType.identifier))
            }
            .task(id: url) { load() }
        } else {
            EmptyView().task(id: url) { load() }
        }
    }

    private func load() {
        let values = try? url.resourceValues(forKeys: [.contentTypeKey, .isDirectoryKey])
        guard values?.isDirectory != true, let type = values?.contentType else {
            candidates = []
            return
        }
        contentType = type
        defaultApplication = NSWorkspace.shared.urlForApplication(toOpen: url)
        var applications = NSWorkspace.shared.urlsForApplications(toOpen: url)
        if let defaultApplication, !applications.contains(defaultApplication) { applications.insert(defaultApplication, at: 0) }
        candidates = Array(applications.prefix(20))
    }

    private func setDefault(_ application: URL, for type: UTType) {
        Task {
            do {
                try await NSWorkspace.shared.setDefaultApplication(at: application, toOpen: type)
                defaultApplication = application
                errorMessage = nil
            } catch {
                errorMessage = error.localizedDescription
            }
        }
    }
}

/// Count and total size of several items, including the contents of folders.
private struct MultipleItemsSummary: View {
    let urls: [URL]
    @State private var totalSize: Int64?
    @State private var fileCount = 0
    @State private var folderCount = 0

    var body: some View {
        Section {
            LabeledContent(String(localized: "Selected"), value: String(format: String(localized: "%lld items"), Int64(urls.count)))
            if let totalSize {
                LabeledContent(String(localized: "Files"), value: fileCount.formatted())
                LabeledContent(String(localized: "Folders"), value: folderCount.formatted())
                LabeledContent(String(localized: "Size"), value: ByteCountFormatter.string(fromByteCount: totalSize, countStyle: .file))
            } else {
                HStack {
                    ProgressView().controlSize(.small)
                    Text("Calculating…").foregroundStyle(.secondary)
                }
            }
        }
        MultipleItemsActions(urls: urls)
        Section {
            ForEach(urls, id: \.self) { url in
                Label(url.lastPathComponent, systemImage: "doc").lineLimit(1).truncationMode(.middle)
            }
        }
        .task(id: urls) {
            var size: Int64 = 0, files = 0, folders = 0
            for url in urls {
                let values = try? url.resourceValues(forKeys: [.isDirectoryKey, .fileSizeKey])
                if values?.isDirectory == true {
                    folders += 1
                    guard let statistics = await FolderStatistics.compute(for: url) else { return }
                    size += statistics.totalSize
                    files += statistics.fileCount
                    folders += statistics.folderCount
                } else {
                    files += 1
                    size += Int64(values?.fileSize ?? 0)
                }
            }
            (totalSize, fileCount, folderCount) = (size, files, folders)
        }
    }
}
