import QuickLook
import SwiftUI

/// Finds large, recent, old, duplicate files or empty folders below a folder.
/// Scans run off the main actor and can be cancelled; nothing is changed until
/// the user chooses Move to Trash and confirms.
struct FindInFolderView: View {
    enum Mode: String, CaseIterable, Identifiable {
        case large, recent, empty, duplicates, old
        var id: String { rawValue }

        var title: String {
            switch self {
            case .large: String(localized: "Large Files")
            case .recent: String(localized: "Recently Modified")
            case .empty: String(localized: "Empty Folders")
            case .duplicates: String(localized: "Duplicates")
            case .old: String(localized: "Old Files")
            }
        }
    }

    let session: BrowserSession
    let folder: URL
    @Environment(\.dismiss) private var dismiss

    @State private var mode = Mode.large
    @State private var thresholdMB = 100
    @State private var recentDays = 7
    @State private var oldDays = 365
    @State private var outcome: FolderFinder.Outcome?
    @State private var examined = 0
    @State private var task: Task<Void, Never>?
    @State private var selection: Set<URL> = []
    @State private var previewURL: URL?
    @State private var isConfirmingTrash = false

    private static let thresholds = [10, 50, 100, 500, 1024, 5120]
    private static let recentChoices = [1, 7, 30, 90]
    private static let oldChoices = [90, 180, 365, 730, 1825]

    private var isScanning: Bool { task != nil }
    private var matches: [FolderFinder.Match] { outcome?.matches ?? [] }
    private var selectedMatches: [FolderFinder.Match] { matches.filter { selection.contains($0.url) } }

    private var criterion: FolderFinder.Criterion {
        switch mode {
        case .large: .largeFiles(minimumSize: Int64(thresholdMB) * 1024 * 1024)
        case .recent: .recentlyModified(days: recentDays)
        case .empty: .emptyFolders
        case .duplicates: .duplicates
        case .old: .oldFiles(days: oldDays)
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(String(format: String(localized: "Find in “%@”"), FileManager.default.displayName(atPath: folder.path)))
                .font(.headline)
            Picker(String(localized: "Find"), selection: $mode) {
                ForEach(Mode.allCases) { Text($0.title).tag($0) }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            HStack {
                parameterControl
                Spacer()
                if isScanning {
                    ProgressView().controlSize(.small)
                    Text(String(format: String(localized: "%lld items examined"), Int64(examined)))
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                    Button(String(localized: "Stop")) { stop() }
                } else {
                    Button(String(localized: "Find")) { scan() }
                        .primaryActionButtonStyle()
                        .keyboardShortcut(.defaultAction)
                }
            }
            results
                .frame(height: 320)
            HStack {
                summary
                Spacer()
                Button(String(localized: "Reveal")) { reveal() }
                    .disabled(selection.count != 1)
                Button(String(localized: "Quick Look")) { previewURL = selectedMatches.first?.url }
                    .disabled(selection.isEmpty)
                Button(String(localized: "Copy List")) { copyList() }
                    .disabled(matches.isEmpty)
                Button(String(localized: "Move to Trash…"), role: .destructive) { isConfirmingTrash = true }
                    .disabled(selection.isEmpty)
                Button(String(localized: "Done")) { dismiss() }
                    .keyboardShortcut(.cancelAction)
            }
        }
        .padding(16)
        .frame(width: 760)
        .quickLookPreview($previewURL, in: selectedMatches.map(\.url))
        .confirmationDialog(String(format: String(localized: "Move %lld items to the Trash?"), Int64(selection.count)),
                            isPresented: $isConfirmingTrash) {
            Button(String(localized: "Move to Trash"), role: .destructive) { trashSelection() }
        } message: {
            Text("You can restore them from the Trash.")
        }
        .onChange(of: mode) { _, _ in reset() }
        .onChange(of: thresholdMB) { _, _ in reset() }
        .onChange(of: recentDays) { _, _ in reset() }
        .onChange(of: oldDays) { _, _ in reset() }
        .onDisappear { task?.cancel() }
    }

    @ViewBuilder
    private var parameterControl: some View {
        switch mode {
        case .large:
            Picker(String(localized: "At Least"), selection: $thresholdMB) {
                ForEach(Self.thresholds, id: \.self) { megabytes in
                    Text(ByteCountFormatter.string(fromByteCount: Int64(megabytes) * 1024 * 1024, countStyle: .file)).tag(megabytes)
                }
            }
            .fixedSize()
        case .recent:
            Picker(String(localized: "Modified Within"), selection: $recentDays) {
                ForEach(Self.recentChoices, id: \.self) { Text(Self.dayText($0)).tag($0) }
            }
            .fixedSize()
        case .old:
            Picker(String(localized: "Not Modified For"), selection: $oldDays) {
                ForEach(Self.oldChoices, id: \.self) { Text(Self.dayText($0)).tag($0) }
            }
            .fixedSize()
        case .empty:
            Text("Folders that contain no items.").foregroundStyle(.secondary)
        case .duplicates:
            Text("Files with identical contents, compared by SHA-256.").foregroundStyle(.secondary)
        }
    }

    private static func dayText(_ days: Int) -> String {
        Duration.seconds(days * 86400).formatted(.units(allowed: [.days], width: .wide))
    }

    @ViewBuilder
    private var results: some View {
        if let outcome {
            if outcome.matches.isEmpty {
                ContentUnavailableView(String(localized: "No Matches"), systemImage: "magnifyingglass",
                                       description: Text("Nothing in this folder matches."))
            } else {
                table
            }
        } else if isScanning {
            ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            ContentUnavailableView(String(localized: "Choose What to Find"), systemImage: "doc.text.magnifyingglass",
                                   description: Text("Subfolders are searched too. Hidden items and package contents are skipped."))
        }
    }

    private var table: some View {
        Table(matches, selection: $selection) {
            TableColumn(String(localized: "Name")) { match in
                HStack(spacing: 6) {
                    // Identical files share a group number.
                    if let group = match.group {
                        Text(String(group)).monospacedDigit().foregroundStyle(.secondary).frame(minWidth: 22, alignment: .trailing)
                    }
                    Label {
                        Text(match.url.lastPathComponent).lineLimit(1)
                    } icon: {
                        Image(systemName: match.isDirectory ? "folder" : "doc")
                    }
                }
            }
            .width(min: 140, ideal: 220)
            TableColumn(String(localized: "Location")) { match in
                Text(relativeLocation(of: match.url)).lineLimit(1).truncationMode(.middle).foregroundStyle(.secondary)
            }
            TableColumn(String(localized: "Size")) { match in
                Text(match.isDirectory ? "" : ByteCountFormatter.string(fromByteCount: match.size, countStyle: .file))
                    .monospacedDigit()
            }
            .width(min: 60, ideal: 80, max: 110)
            TableColumn(String(localized: "Date Modified")) { match in
                Text(match.modified.formatted(date: .numeric, time: .shortened))
            }
            .width(min: 100, ideal: 130, max: 170)
        }
        .contextMenu(forSelectionType: URL.self) { urls in
            if urls.count == 1 { Button(String(localized: "Reveal")) { selection = urls; reveal() } }
            Button(String(localized: "Quick Look")) { selection = urls; previewURL = urls.first }
            Button(String(localized: "Move to Trash…"), role: .destructive) { selection = urls; isConfirmingTrash = true }
        } primaryAction: { urls in
            if urls.count == 1 { selection = urls; reveal() }
        }
    }

    @ViewBuilder
    private var summary: some View {
        if let outcome, !outcome.matches.isEmpty {
            let size = (selection.isEmpty ? outcome.matches : selectedMatches).reduce(Int64(0)) { $0 + $1.size }
            let count = selection.isEmpty ? outcome.matches.count : selection.count
            let format = selection.isEmpty ? String(localized: "%lld found, %@") : String(localized: "%lld selected, %@")
            Text(String(format: format, Int64(count), ByteCountFormatter.string(fromByteCount: size, countStyle: .file))
                 + (outcome.isTruncated ? " " + String(localized: "(first results only)") : ""))
                .foregroundStyle(.secondary)
        }
    }

    private func relativeLocation(of url: URL) -> String {
        let parent = url.deletingLastPathComponent().path
        let base = folder.path
        if parent == base { return "." }
        let prefix = base == "/" ? "/" : base + "/"
        return parent.hasPrefix(prefix) ? String(parent.dropFirst(prefix.count)) : parent
    }

    // MARK: Actions

    private func scan() {
        task?.cancel()
        outcome = nil
        selection = []
        examined = 0
        let folder = folder
        let criterion = criterion
        task = Task {
            let result = await FolderFinder.scan(folder, for: criterion) { count in
                Task { @MainActor in examined = max(examined, count) }
            }
            guard !Task.isCancelled else { return }
            outcome = result
            task = nil
        }
    }

    private func stop() {
        task?.cancel()
        task = nil
    }

    private func reset() {
        stop()
        outcome = nil
        selection = []
    }

    private func reveal() {
        guard let url = selection.first, selection.count == 1 else { return }
        dismiss()
        session.revealInList(url)
    }

    private func copyList() {
        let listed = selection.isEmpty ? matches : selectedMatches
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(listed.map(\.url.path).joined(separator: "\n"), forType: .string)
    }

    private func trashSelection() {
        let chosen = selectedMatches
        session.model.delete(chosen.map(\.item))
        let removed = Set(chosen.map(\.url))
        outcome?.matches.removeAll { removed.contains($0.url) }
        selection = []
    }
}
