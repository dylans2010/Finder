import SwiftUI

/// Suggests a name for each selected file, then renames the checked ones
/// together once the user confirms.
struct SuggestNamesView: View {
    let session: BrowserSession
    @Environment(\.dismiss) private var dismiss

    @State private var proposals: [BatchNameSuggestions.Proposal] = []
    @State private var completed = 0
    @State private var isWorking = false
    @State private var isApplying = false
    @State private var task: Task<Void, Never>?

    private struct Row: Identifiable {
        let index: Int
        let change: BatchRename.Change
        var id: URL { change.url }
    }

    var body: some View {
        let changes = BatchNameSuggestions.plan(proposals)
        let pending = changes.filter { !$0.isUnchanged }
        let canApply = !pending.isEmpty && pending.allSatisfy { $0.problem == nil } && !isWorking && !isApplying
        VStack(alignment: .leading, spacing: 12) {
            Text(String(format: String(localized: "Suggest Names for %lld Files"), Int64(proposals.count)))
                .font(.headline)
            switch FileIntelligence.availability {
            case .unavailable(let reason):
                IntelligenceUnavailableLabel(reason: reason)
            case .available:
                if isWorking {
                    HStack {
                        ProgressView(value: Double(completed), total: Double(max(proposals.count, 1)))
                        Text(String(format: String(localized: "%lld of %lld"), Int64(completed), Int64(proposals.count)))
                            .monospacedDigit().foregroundStyle(.secondary)
                        Button(String(localized: "Stop")) { task?.cancel() }
                    }
                }
                Table(changes.enumerated().map { Row(index: $0.offset, change: $0.element) }) {
                    TableColumn("") { row in
                        Toggle("", isOn: $proposals[row.index].isIncluded)
                            .labelsHidden()
                            .disabled(proposals[row.index].suggestion == nil || isApplying)
                    }
                    .width(24)
                    TableColumn(String(localized: "Current Name")) { row in Text(row.change.url.lastPathComponent) }
                    TableColumn(String(localized: "Suggested Name")) { row in
                        suggestionCell(proposals[row.index], change: row.change)
                    }
                }
                .frame(height: 260)
            }
            HStack {
                Text("Runs on this Mac. File extensions are kept. Suggestions can be wrong; review them before renaming.")
                    .font(.callout).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer()
                Button(String(localized: "Cancel"), role: .cancel) { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Button(String(format: String(localized: "Rename %lld Items"), Int64(pending.count))) { apply(changes) }
                    .primaryActionButtonStyle()
                    .disabled(!canApply)
            }
        }
        .padding(16)
        .frame(width: 620)
        .onAppear(perform: start)
        .onDisappear { task?.cancel() }
    }

    @ViewBuilder
    private func suggestionCell(_ proposal: BatchNameSuggestions.Proposal, change: BatchRename.Change) -> some View {
        if let failure = proposal.failure {
            Label(failure, systemImage: "exclamationmark.triangle").foregroundStyle(.secondary)
        } else if let suggestion = proposal.suggestion {
            if let problem = change.problem {
                Label("\(suggestion) — \(problem)", systemImage: "exclamationmark.triangle").foregroundStyle(.red)
            } else {
                Text(suggestion).foregroundStyle(proposal.isIncluded && !change.isUnchanged ? .primary : .secondary)
            }
        } else {
            Text("Waiting…").foregroundStyle(.secondary)
        }
    }

    /// The selection is fixed when the sheet opens, so rows cannot shift under the review.
    private func start() {
        guard proposals.isEmpty else { return }
        let urls = session.selectedItems.filter { !$0.isDirectory }.map(\.url)
            .prefix(BatchNameSuggestions.selectionLimit.upperBound)
        proposals = urls.map { BatchNameSuggestions.Proposal(url: $0, isIncluded: false) }
        guard FileIntelligence.availability == .available else { return }
        isWorking = true
        task = Task {
            for index in proposals.indices {
                if Task.isCancelled { break }
                let url = proposals[index].url
                do {
                    let name = try await FileIntelligence.suggestName(for: url)
                    guard !Task.isCancelled else { break }
                    proposals[index].suggestion = name
                    proposals[index].isIncluded = name != url.lastPathComponent
                } catch is CancellationError {
                    break
                } catch {
                    proposals[index].failure = error.localizedDescription
                }
                completed += 1
            }
            for index in proposals.indices where proposals[index].suggestion == nil && proposals[index].failure == nil {
                proposals[index].failure = String(localized: "Stopped")
            }
            isWorking = false
        }
    }

    private func apply(_ changes: [BatchRename.Change]) {
        isApplying = true
        let model = session.model
        let history = session.intelligenceHistory
        Task {
            let result = await BatchNameSuggestions.apply(changes)
            result.failures.forEach { model.report($0) }
            if !result.applied.isEmpty {
                history.record(IntelligenceHistoryEntry(
                    action: .batchRename, folderPath: result.applied[0].url.deletingLastPathComponent().path,
                    renames: result.applied.map { .init(oldName: $0.url.lastPathComponent, newName: $0.newName) }))
            }
            model.selection = []
            model.reload()
            dismiss()
        }
    }
}
