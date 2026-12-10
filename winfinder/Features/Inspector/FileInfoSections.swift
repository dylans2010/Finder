import QuickLookThumbnailing
import SwiftUI

/// The information shown for one item, shared by the inspector and Get Info.
/// Everything is loaded off the main actor and reloaded when `url` changes.
struct FileInfoSections: View {
    let url: URL
    @Environment(BrowserSession.self) private var session: BrowserSession?
    @AppStorage(PreferenceKey.settingsShowAdvancedMetadata) private var showsAdvancedMetadata = PreferenceDefaults.showAdvancedMetadata

    @State private var details: FileDetails?
    @State private var loadError: String?
    @State private var thumbnail: NSImage?
    @State private var statistics: FolderStatistics?
    @State private var isComputingStatistics = false
    @State private var statisticsTask: Task<Void, Never>?

    var body: some View {
        Group {
            if let details {
                header(details)
                general(details)
                if details.isDirectory { folderSection }
                if details.imagePixelSize != nil || details.pdfPageCount != nil || !details.imageMetadata.isEmpty
                    || !details.mediaMetadata.isEmpty {
                    moreInfo(details)
                }
                if let preview = details.textPreview { textPreview(preview) }
                permissions(details)
                if !details.isDirectory {
                    ChecksumSection(url: url)
                    IntelligenceSection(url: url)
                }
            } else if let loadError {
                Section { Label(loadError, systemImage: "exclamationmark.triangle") }
            } else {
                Section { ProgressView().controlSize(.small).frame(maxWidth: .infinity) }
            }
        }
        .task(id: url) { await load() }
        .onDisappear { statisticsTask?.cancel() }
    }

    private func load() async {
        statisticsTask?.cancel()
        details = nil
        loadError = nil
        thumbnail = nil
        statistics = nil
        isComputingStatistics = false
        do { details = try await FileDetails.load(url) }
        catch { loadError = error.localizedDescription }
        let request = QLThumbnailGenerator.Request(
            fileAt: url, size: CGSize(width: 192, height: 192),
            scale: NSScreen.main?.backingScaleFactor ?? 2, representationTypes: .all)
        if let representation = try? await QLThumbnailGenerator.shared.generateBestRepresentation(for: request),
           !Task.isCancelled {
            thumbnail = representation.nsImage
        }
    }

    // MARK: Sections

    private func header(_ details: FileDetails) -> some View {
        Section {
            VStack(spacing: 6) {
                Image(nsImage: thumbnail ?? NSWorkspace.shared.icon(forFile: url.path))
                    .resizable()
                    .scaledToFit()
                    .frame(maxHeight: 96)
                    .accessibilityHidden(true)
                Text(details.name)
                    .font(.headline)
                    .multilineTextAlignment(.center)
                    .textSelection(.enabled)
                if let kind = details.kind {
                    Text(kind).font(.callout).foregroundStyle(.secondary)
                }
            }
            .frame(maxWidth: .infinity)
        }
    }

    private func general(_ details: FileDetails) -> some View {
        Section(String(localized: "General")) {
            row(String(localized: "Where"), (url.deletingLastPathComponent().path as NSString).abbreviatingWithTildeInPath)
            if let size = details.size {
                row(String(localized: "Size"), ByteCountFormatter.string(fromByteCount: size, countStyle: .file))
            }
            if let allocated = details.allocatedSize {
                row(String(localized: "On Disk"), ByteCountFormatter.string(fromByteCount: allocated, countStyle: .file))
            }
            row(String(localized: "Created"), details.created?.formatted(date: .abbreviated, time: .shortened))
            row(String(localized: "Modified"), details.modified?.formatted(date: .abbreviated, time: .shortened))
            row(String(localized: "Last Opened"), details.lastOpened?.formatted(date: .abbreviated, time: .shortened))
            if showsAdvancedMetadata { row(String(localized: "Type Identifier"), details.typeIdentifier) }
            row(String(localized: "Tags"), details.tags.joined(separator: ", "))
            if details.isSymbolicLink { row(String(localized: "Link Target"), details.linkDestination) }
            if details.isAlias { row(String(localized: "Alias Target"), details.linkDestination) }
            if details.isPackage { row(String(localized: "Package"), String(localized: "Yes")) }
            if details.isHidden { row(String(localized: "Hidden"), String(localized: "Yes")) }
            if details.isLocked { row(String(localized: "Locked"), String(localized: "Yes")) }
        }
    }

    private var folderSection: some View {
        Section(String(localized: "Contents")) {
            if let statistics {
                row(String(localized: "Files"), statistics.fileCount.formatted())
                row(String(localized: "Folders"), statistics.folderCount.formatted())
                row(String(localized: "Hidden Items"), statistics.hiddenCount.formatted())
                row(String(localized: "Size"), ByteCountFormatter.string(fromByteCount: statistics.totalSize, countStyle: .file))
                row(String(localized: "On Disk"), ByteCountFormatter.string(fromByteCount: statistics.allocatedSize, countStyle: .file))
            } else if isComputingStatistics {
                HStack {
                    ProgressView().controlSize(.small)
                    Text("Calculating…").foregroundStyle(.secondary)
                    Spacer()
                    Button(String(localized: "Cancel")) {
                        statisticsTask?.cancel()
                        isComputingStatistics = false
                    }
                }
            } else {
                // On demand: walking a large folder is expensive.
                Button(String(localized: "Calculate Size")) { computeStatistics() }
            }
        }
    }

    private func computeStatistics() {
        isComputingStatistics = true
        let folder = url
        statisticsTask = Task {
            let result = await FolderStatistics.compute(for: folder)
            guard !Task.isCancelled, folder == url else { return }
            statistics = result
            isComputingStatistics = false
        }
    }

    private func moreInfo(_ details: FileDetails) -> some View {
        Section(String(localized: "More Info")) {
            if let size = details.imagePixelSize {
                row(String(localized: "Dimensions"), "\(Int(size.width)) × \(Int(size.height))")
            }
            if let pages = details.pdfPageCount {
                row(String(localized: "Pages"), pages.formatted())
            }
            ForEach(details.imageMetadata.sorted(by: { $0.key < $1.key }), id: \.key) { key, value in
                row(key, value)
            }
            ForEach(details.mediaMetadata, id: \.label) { fact in
                row(fact.label, fact.value)
            }
        }
    }

    private func permissions(_ details: FileDetails) -> some View {
        Section(String(localized: "Permissions")) {
            row(String(localized: "Owner"), details.owner)
            row(String(localized: "Group"), details.group)
            if showsAdvancedMetadata { row(String(localized: "Mode"), details.permissionsDescription) }
            row(String(localized: "You Can"), [
                details.isReadable ? String(localized: "Read") : nil,
                details.isWritable ? String(localized: "Write") : nil,
                details.isExecutable ? (details.isDirectory ? String(localized: "Open") : String(localized: "Execute")) : nil,
            ].compactMap { $0 }.joined(separator: ", "))
            if showsAdvancedMetadata, let acl = details.accessControlList {
                LabeledContent(String(localized: "Access Control")) {
                    Text(acl).font(.caption.monospaced()).textSelection(.enabled).multilineTextAlignment(.trailing)
                }
            }
            if session != nil, details.posixPermissions != nil {
                PermissionEditor(url: url, currentMode: details.posixPermissions ?? 0) { await load() }
            }
        }
    }

    private func textPreview(_ text: String) -> some View {
        Section(String(localized: "Preview")) {
            Text(text)
                .font(.caption.monospaced())
                .lineLimit(12)
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    @ViewBuilder
    private func row(_ label: String, _ value: String?) -> some View {
        if let value, !value.isEmpty {
            LabeledContent(label) {
                Text(value)
                    .textSelection(.enabled)
                    .multilineTextAlignment(.trailing)
            }
        }
    }
}

/// Checksum calculation and comparison for one file.
private struct ChecksumSection: View {
    let url: URL
    @State private var algorithm = ChecksumAlgorithm.sha256
    @State private var result: String?
    @State private var errorMessage: String?
    @State private var isComputing = false
    @State private var expected = ""
    @State private var task: Task<Void, Never>?

    var body: some View {
        Section {
            Picker(String(localized: "Algorithm"), selection: $algorithm) {
                ForEach(ChecksumAlgorithm.allCases) { algorithm in
                    Text(algorithm.isLegacy ? "\(algorithm.rawValue) (\(String(localized: "legacy")))" : algorithm.rawValue)
                        .tag(algorithm)
                }
            }
            if let result {
                Text(result)
                    .font(.caption.monospaced())
                    .textSelection(.enabled)
                TextField(String(localized: "Compare With"), text: $expected, prompt: Text("Paste a checksum"))
                if !expected.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    if FileChecksum.matches(result, expected: expected) {
                        Label(String(localized: "Checksums match"), systemImage: "checkmark.circle.fill").foregroundStyle(.green)
                    } else {
                        Label(String(localized: "Checksums differ"), systemImage: "xmark.circle.fill").foregroundStyle(.red)
                    }
                }
            } else if isComputing {
                HStack {
                    ProgressView().controlSize(.small)
                    Spacer()
                    Button(String(localized: "Cancel")) { cancel() }
                }
            } else {
                Button(String(localized: "Calculate Checksum")) { compute() }
            }
            if let errorMessage {
                Label(errorMessage, systemImage: "exclamationmark.triangle").foregroundStyle(.red)
            }
        } header: {
            Text("Checksum")
        } footer: {
            if algorithm.isLegacy {
                Text("SHA-1 and MD5 are not secure. Use them only to compare against a checksum published in that format.")
            }
        }
        .onChange(of: algorithm) { _, _ in cancel() }
        .onChange(of: url) { _, _ in cancel() }
        .onDisappear { task?.cancel() }
    }

    private func cancel() {
        task?.cancel()
        isComputing = false
        result = nil
        errorMessage = nil
    }

    private func compute() {
        isComputing = true
        errorMessage = nil
        let algorithm = algorithm
        let url = url
        task = Task {
            do {
                let checksum = try await FileChecksum.compute(algorithm, of: url)
                guard !Task.isCancelled else { return }
                result = checksum
            } catch is CancellationError {
                return
            } catch {
                errorMessage = error.localizedDescription
            }
            isComputing = false
        }
    }
}

/// Changes an item's POSIX mode. Shown only in a browser window, and applied
/// only after the user confirms the exact change.
private struct PermissionEditor: View {
    let url: URL
    let currentMode: Int
    let onChange: () async -> Void
    @Environment(BrowserSession.self) private var session: BrowserSession?
    @State private var text = ""
    @State private var isConfirming = false

    private var newMode: Int? {
        guard (3...4).contains(text.count), let mode = Int(text, radix: 8) else { return nil }
        return mode
    }

    var body: some View {
        LabeledContent(String(localized: "Change Mode")) {
            HStack {
                TextField(String(localized: "Mode"), text: $text, prompt: Text(verbatim: String(currentMode & 0o777, radix: 8)))
                    .labelsHidden()
                    .frame(width: 60)
                    .font(.body.monospaced())
                Button(String(localized: "Apply")) { isConfirming = true }
                    .disabled(newMode == nil || newMode == currentMode & 0o7777)
            }
        }
        .confirmationDialog(
            String(format: String(localized: "Change permissions of “%@” to %@?"), url.lastPathComponent, text),
            isPresented: $isConfirming, titleVisibility: .visible
        ) {
            Button(String(localized: "Change Permissions")) {
                guard let newMode, let session else { return }
                session.model.setPermissions(newMode, of: url)
                text = ""
                Task { await onChange() }
            }
            Button(String(localized: "Cancel"), role: .cancel) {}
        } message: {
            Text("Enter an octal mode such as 644 or 755. This changes who can read, write and run the item.")
        }
    }
}
