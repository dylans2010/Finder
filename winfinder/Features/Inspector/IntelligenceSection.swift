import SwiftUI

/// On-device suggestions for one file. Nothing runs until the user asks, and a
/// suggested name is only ever applied by the user pressing Rename.
struct IntelligenceSection: View {
    let url: URL
    @Environment(BrowserSession.self) private var session: BrowserSession?

    @State private var suggestedName: String?
    @State private var summary: String?
    @State private var suggestedTags: [String]?
    @State private var errorMessage: String?
    @State private var isWorking = false
    @State private var task: Task<Void, Never>?

    var body: some View {
        CollapsibleSection(.intelligence) {
            switch FileIntelligence.availability {
            case .unavailable(let reason):
                Label(reason, systemImage: "info.circle").foregroundStyle(.secondary)
            case .available:
                if isWorking {
                    HStack {
                        ProgressView().controlSize(.small)
                        Spacer()
                        Button(String(localized: "Cancel")) { reset() }
                    }
                } else {
                    HStack {
                        Button(String(localized: "Suggest Name")) { run { suggestedName = try await FileIntelligence.suggestName(for: url) } }
                        Button(String(localized: "Summarize")) { run { summary = try await FileIntelligence.summarize(url) } }
                        Button(String(localized: "Suggest Tags")) { run { suggestedTags = try await FileIntelligence.suggestTags(for: url) } }
                    }
                }
                if let suggestedName {
                    LabeledContent(String(localized: "Current Name"), value: url.lastPathComponent)
                    LabeledContent(String(localized: "Suggested Name")) {
                        Text(suggestedName).textSelection(.enabled)
                    }
                    if let session, suggestedName != url.lastPathComponent {
                        if FileManager.default.fileExists(atPath: url.deletingLastPathComponent().appendingPathComponent(suggestedName).path) {
                            Label(String(localized: "An item with this name already exists"), systemImage: "exclamationmark.triangle")
                                .foregroundStyle(.orange)
                        } else {
                            Button(String(localized: "Rename")) { apply(suggestedName, in: session) }
                        }
                    }
                }
                if let suggestedTags {
                    LabeledContent(String(localized: "Suggested Tags"), value: suggestedTags.joined(separator: ", "))
                    Button(String(localized: "Add Tags")) { addTags(suggestedTags) }
                }
                if let summary {
                    Text(summary).textSelection(.enabled)
                }
                if let errorMessage {
                    Label(errorMessage, systemImage: "exclamationmark.triangle").foregroundStyle(.secondary)
                }
            }
            Text("Runs on this Mac using Apple Intelligence. File contents are not sent anywhere. Suggestions can be wrong; review them before applying.")
                .font(.caption).foregroundStyle(.secondary)
        }
        .onChange(of: url) { _, _ in reset() }
        .onDisappear { task?.cancel() }
    }

    private func reset() {
        task?.cancel()
        isWorking = false
        suggestedName = nil
        summary = nil
        suggestedTags = nil
        errorMessage = nil
    }

    private func run(_ operation: @escaping () async throws -> Void) {
        errorMessage = nil
        isWorking = true
        task = Task {
            do { try await operation() }
            catch is CancellationError { return }
            catch { if !Task.isCancelled { errorMessage = error.localizedDescription } }
            if !Task.isCancelled { isWorking = false }
        }
    }

    /// Adds the suggested tags to the file's existing ones.
    private func addTags(_ tags: [String]) {
        do {
            let existing = FileTags.tags(of: url)
            try FileTags.setTags(FileTags.parse((existing + tags).joined(separator: ",")), on: url)
            let added = tags.filter { tag in !existing.contains { $0.caseInsensitiveCompare(tag) == .orderedSame } }
            if !added.isEmpty {
                IntelligenceHistory.shared.record(IntelligenceHistoryEntry(
                    action: .addTags, folderPath: url.deletingLastPathComponent().path, fileName: url.lastPathComponent, tags: added))
            }
            suggestedTags = nil
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func apply(_ name: String, in session: BrowserSession) {
        guard let item = session.model.displayed.first(where: { $0.url == url }) else { return }
        session.model.rename(item, to: name)
        // The rename reports its own failure; record only one that took effect.
        let destination = url.deletingLastPathComponent().appendingPathComponent(name)
        if FileManager.default.fileExists(atPath: destination.path) {
            session.intelligenceHistory.record(IntelligenceHistoryEntry(
                action: .rename, folderPath: url.deletingLastPathComponent().path,
                renames: [.init(oldName: url.lastPathComponent, newName: name)]))
        }
        suggestedName = nil
    }
}
