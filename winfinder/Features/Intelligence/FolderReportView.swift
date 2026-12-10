import AppKit
import SwiftUI

/// Statistics for the current folder and, when the model is available, a short
/// description written from those statistics and the item names only.
struct FolderReportView: View {
    let session: BrowserSession
    @Environment(\.dismiss) private var dismiss

    @State private var report: FolderReport?
    @State private var summary: String?
    @State private var summaryError: String?
    @State private var isDescribing = false
    @State private var task: Task<Void, Never>?

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(String(format: String(localized: "Describe “%@”"),
                        FileManager.default.displayName(atPath: session.model.currentPath)))
                .font(.headline)
            if let report {
                Form {
                    Section(String(localized: "Description")) { descriptionContent }
                    Section(String(localized: "Contents")) {
                        LabeledContent(String(localized: "Files"), value: report.fileCount.formatted())
                        LabeledContent(String(localized: "Folders"), value: report.folderCount.formatted())
                        LabeledContent(String(localized: "Total Size"),
                                       value: ByteCountFormatter.string(fromByteCount: report.totalSize, countStyle: .file))
                        if report.isTruncated {
                            Label(String(format: String(localized: "Only the first %lld items were counted."), Int64(FolderReport.itemLimit)),
                                  systemImage: "exclamationmark.triangle").foregroundStyle(.secondary)
                        }
                    }
                    if !report.categoryCounts.isEmpty {
                        Section(String(localized: "By Kind")) {
                            ForEach(FolderReport.Category.allCases.filter { report.categoryCounts[$0] != nil }, id: \.self) { category in
                                LabeledContent(category.title, value: (report.categoryCounts[category] ?? 0).formatted())
                            }
                        }
                    }
                    if !report.extensionCounts.isEmpty {
                        Section(String(localized: "Extensions")) {
                            ForEach(report.topExtensions.prefix(10), id: \.ext) { entry in
                                LabeledContent(entry.ext.isEmpty ? String(localized: "No Extension") : entry.ext,
                                               value: entry.count.formatted())
                            }
                        }
                    }
                    if !report.largest.isEmpty {
                        Section(String(localized: "Largest Files")) {
                            ForEach(report.largest, id: \.path) { entry in
                                LabeledContent(entry.path,
                                               value: ByteCountFormatter.string(fromByteCount: entry.size, countStyle: .file))
                            }
                        }
                    }
                    if let oldest = report.oldest, let newest = report.newest {
                        Section(String(localized: "Modified")) {
                            LabeledContent(String(localized: "Oldest")) { dated(oldest) }
                            LabeledContent(String(localized: "Newest")) { dated(newest) }
                        }
                    }
                }
                .formStyle(.grouped)
            } else {
                HStack {
                    ProgressView().controlSize(.small)
                    Text("Counting items…").foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            HStack {
                Text("Only names, sizes, dates and types are read, never file contents.")
                    .font(.callout).foregroundStyle(.secondary)
                Spacer()
                Button(String(localized: "Copy"), action: copy).disabled(report == nil)
                Button(String(localized: "Done")) { dismiss() }
                    .keyboardShortcut(.defaultAction)
                    .primaryActionButtonStyle()
            }
        }
        .padding(16)
        .frame(width: 520, height: 560)
        .onAppear(perform: start)
        .onDisappear { task?.cancel() }
    }

    @ViewBuilder
    private var descriptionContent: some View {
        switch FileIntelligence.availability {
        case .unavailable(let reason):
            IntelligenceUnavailableLabel(reason: reason)
        case .available:
            if isDescribing {
                HStack {
                    ProgressView().controlSize(.small)
                    Text("Writing a description…").foregroundStyle(.secondary)
                    Spacer()
                    Button(String(localized: "Stop")) { task?.cancel(); isDescribing = false }
                }
            } else if let summary {
                Text(summary).textSelection(.enabled)
            } else if let summaryError {
                Label(summaryError, systemImage: "exclamationmark.triangle").foregroundStyle(.secondary)
            }
        }
    }

    private func dated(_ entry: FolderReport.Entry) -> some View {
        VStack(alignment: .trailing) {
            Text(entry.path).lineLimit(1).truncationMode(.middle)
            Text(entry.modified, style: .date).foregroundStyle(.secondary)
        }
    }

    private func start() {
        guard report == nil else { return }
        let folder = session.model.currentURL
        let includeHidden = session.model.showsHiddenFiles
        task = Task {
            guard let computed = await FolderReport.compute(for: folder, includeHidden: includeHidden), !Task.isCancelled else { return }
            report = computed
            guard FileIntelligence.availability == .available, computed.fileCount + computed.folderCount > 0 else { return }
            isDescribing = true
            do {
                let text = try await FileIntelligence.describeFolder(computed)
                if !Task.isCancelled { summary = text }
            } catch is CancellationError {
            } catch {
                if !Task.isCancelled { summaryError = error.localizedDescription }
            }
            if !Task.isCancelled { isDescribing = false }
        }
    }

    private func copy() {
        guard let report else { return }
        var text = report.text()
        if let summary { text = summary + "\n\n" + text }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
    }
}
