import SwiftUI

/// One-way sync from the current folder to a folder the user chooses, applied
/// only after the plan is shown. Replaced and removed items go to the Trash.
struct SyncFolderView: View {
    let session: BrowserSession
    @Environment(\.dismiss) private var dismiss
    @State private var source: URL?
    @State private var destination: URL?
    @State private var plan: FolderSync.Plan?
    @State private var planError: String?
    @State private var isPlanning = false
    @State private var includeRemovals = false
    @State private var isApplying = false
    @State private var completed = 0
    @State private var task: Task<Void, Never>?

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Sync Folder").font(.headline)
            LabeledContent(String(localized: "From"), value: display(source))
            LabeledContent(String(localized: "To")) {
                HStack {
                    Text(display(destination)).foregroundStyle(.secondary)
                    Button(String(localized: "Choose…"), action: choose).disabled(isApplying)
                }
            }
            content.frame(height: 280)
            if let plan {
                summary(plan)
                Toggle(String(format: String(localized: "Also remove items not in source (%lld)"), Int64(plan.count(.remove))),
                       isOn: $includeRemovals)
                    .disabled(isApplying || plan.count(.remove) == 0)
            }
            HStack {
                if isApplying {
                    ProgressView(value: Double(completed), total: Double(max(applicableItems.count, 1)))
                        .frame(width: 140)
                    Text("\(completed) of \(applicableItems.count)").monospacedDigit().foregroundStyle(.secondary)
                } else {
                    Text("Updated and removed items are moved to the Trash.").font(.callout).foregroundStyle(.secondary)
                }
                Spacer()
                if isApplying {
                    Button(String(localized: "Stop")) { task?.cancel() }
                } else {
                    Button(String(localized: "Close")) { dismiss() }
                        .keyboardShortcut(.cancelAction)
                    Button(String(format: String(localized: "Sync %lld Items"), Int64(applicableItems.count)), action: apply)
                        .primaryActionButtonStyle()
                        .disabled(applicableItems.isEmpty)
                }
            }
        }
        .padding(16)
        .frame(width: 640)
        .interactiveDismissDisabled(isApplying)
        .onAppear { source = session.model.currentURL }
        .onDisappear { task?.cancel() }
    }

    @ViewBuilder
    private var content: some View {
        if isPlanning {
            ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if let planError {
            ContentUnavailableView(String(localized: "Can’t Sync"), systemImage: "exclamationmark.triangle",
                                   description: Text(planError))
        } else if let plan, plan.items.isEmpty {
            ContentUnavailableView(String(localized: "Already in Sync"), systemImage: "checkmark.circle",
                                   description: Text("The destination has every item in this folder."))
        } else if let plan {
            Table(plan.items) {
                TableColumn(String(localized: "Action")) { item in
                    Text(item.action.title).foregroundStyle(item.action == .remove && !includeRemovals ? .secondary : .primary)
                }
                .width(min: 60, ideal: 70, max: 90)
                TableColumn(String(localized: "Item")) { item in
                    Label(item.relativePath, systemImage: item.isDirectory ? "folder" : "doc")
                        .lineLimit(1).truncationMode(.middle)
                        .foregroundStyle(item.action == .remove && !includeRemovals ? .secondary : .primary)
                }
                TableColumn(String(localized: "Size")) { item in
                    Text(ByteCountFormatter.string(fromByteCount: item.size, countStyle: .file)).monospacedDigit()
                }
                .width(min: 60, ideal: 80, max: 100)
            }
        } else {
            ContentUnavailableView(String(localized: "Choose a Destination Folder"), systemImage: "folder.badge.questionmark",
                                   description: Text("Items missing or older in the destination are copied there."))
        }
    }

    private func summary(_ plan: FolderSync.Plan) -> some View {
        HStack(spacing: 16) {
            ForEach(FolderSync.Action.allCases, id: \.self) { action in
                Text(String(format: String(localized: "%@: %lld (%@)"), action.title, Int64(plan.count(action)),
                            ByteCountFormatter.string(fromByteCount: plan.size(action), countStyle: .file)))
            }
        }
        .font(.callout)
        .monospacedDigit()
    }

    private var applicableItems: [FolderSync.Item] {
        (plan?.items ?? []).filter { $0.action != .remove || includeRemovals }
    }

    private func display(_ url: URL?) -> String {
        url.map { ($0.path as NSString).abbreviatingWithTildeInPath } ?? "—"
    }

    private func choose() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        panel.prompt = String(localized: "Choose")
        panel.directoryURL = source?.deletingLastPathComponent()
        guard panel.runModal() == .OK, let url = panel.url else { return }
        destination = url
        computePlan()
    }

    private func computePlan() {
        guard let source, let destination else { return }
        task?.cancel()
        plan = nil
        planError = nil
        includeRemovals = false
        isPlanning = true
        task = Task {
            do {
                let computed = try await FolderSync.plan(from: source, to: destination)
                guard !Task.isCancelled else { return }
                plan = computed
            } catch {
                planError = error.localizedDescription
            }
            isPlanning = false
        }
    }

    private func apply() {
        guard let source, let destination else { return }
        let items = applicableItems
        let model = session.model
        let trash = model.trash
        let removals = includeRemovals
        completed = 0
        isApplying = true
        task = Task {
            let outcome = await FolderSync.apply(items, from: source, to: destination, includeRemovals: removals,
                                                 trash: trash) { count in
                Task { @MainActor in completed = max(completed, count) }
            }
            completed = outcome.completed
            outcome.errors.forEach(model.report)
            model.operations?.record(FileOperationRecord(kind: .sync, steps: outcome.steps), errors: outcome.errors)
            model.reload()
            isApplying = false
            if outcome.errors.isEmpty && !outcome.wasCancelled {
                dismiss()
            } else {
                // Show what is still different after a partial sync.
                computePlan()
            }
        }
    }
}
