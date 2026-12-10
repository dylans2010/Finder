import SwiftUI

/// Reviews cleanup candidates found in the current folder. Nothing is selected
/// by default and nothing is removed until the user presses Move to Trash.
struct FolderCleanupView: View {
    let session: BrowserSession
    @Environment(\.dismiss) private var dismiss

    @State private var candidates: [FolderAnalysis.Candidate]?
    @State private var selected: Set<String> = []
    @State private var folder = URL(fileURLWithPath: "/")
    @State private var task: Task<Void, Never>?

    private var selectedCandidates: [FolderAnalysis.Candidate] {
        (candidates ?? []).filter { selected.contains($0.id) }
    }

    /// Distinct files chosen; one file can appear under two categories.
    private var selectedURLs: [URL] {
        var seen = Set<URL>()
        return selectedCandidates.map(\.url).filter { seen.insert($0).inserted }
    }

    private var recoverableSize: Int64 {
        var seen = Set<URL>()
        return selectedCandidates.filter { seen.insert($0.url).inserted }.reduce(0) { $0 + $1.size }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(String(format: String(localized: "Clean “%@”"), FileManager.default.displayName(atPath: folder.path)))
                .font(.headline)
            Group {
                if let candidates {
                    if candidates.isEmpty {
                        ContentUnavailableView(String(localized: "Nothing to Clean"), systemImage: "checkmark.circle",
                                               description: Text("No duplicates, empty folders, large files, old installers or temporary files were found."))
                    } else {
                        list(candidates)
                    }
                } else {
                    VStack(spacing: 8) {
                        ProgressView()
                        Text("Analyzing…").foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
            .frame(height: 320)
            HStack {
                if !selected.isEmpty {
                    Text(String(format: String(localized: "%lld selected, %@"), Int64(selectedURLs.count),
                                ByteCountFormatter.string(fromByteCount: recoverableSize, countStyle: .file)))
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Button(String(localized: "Cancel"), role: .cancel) { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Button(String(localized: "Move to Trash"), role: .destructive) {
                    let items = selectedURLs.compactMap { FileItem(contentsOf: $0) }
                    session.model.delete(items)
                    dismiss()
                }
                .disabled(selected.isEmpty)
            }
        }
        .padding(16)
        .frame(width: 620)
        .onAppear {
            folder = session.model.currentURL
            let folder = folder
            task = Task {
                var options = FolderAnalysis.Options()
                let megabytes = UserDefaults.standard.integer(forKey: PreferenceKey.largeFileThresholdMB)
                if megabytes > 0 { options.largeFileThreshold = Int64(megabytes) * 1024 * 1024 }
                let result = await FolderAnalysis.analyze(folder, options: options)
                if !Task.isCancelled { candidates = result ?? [] }
            }
        }
        .onDisappear { task?.cancel() }
    }

    private func list(_ candidates: [FolderAnalysis.Candidate]) -> some View {
        let prefix = folder.path == "/" ? "/" : folder.path + "/"
        return List {
            ForEach(FolderAnalysis.Category.allCases, id: \.self) { category in
                let group = candidates.filter { $0.category == category }
                if !group.isEmpty {
                    Section(category.title) {
                        ForEach(group) { candidate in
                            Toggle(isOn: Binding(
                                get: { selected.contains(candidate.id) },
                                set: { isOn in
                                    if isOn { selected.insert(candidate.id) } else { selected.remove(candidate.id) }
                                }
                            )) {
                                VStack(alignment: .leading, spacing: 1) {
                                    Text(candidate.url.path.hasPrefix(prefix) ? String(candidate.url.path.dropFirst(prefix.count)) : candidate.url.path)
                                        .lineLimit(1)
                                        .truncationMode(.middle)
                                    Text(candidate.reason).font(.caption).foregroundStyle(.secondary)
                                }
                            }
                        }
                    }
                }
            }
        }
        .listStyle(.inset)
    }
}
