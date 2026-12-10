import OSLog
import SwiftUI

/// Per-kind counts and batch changes for several items in one Get Info window.
struct MultipleItemsActions: View {
    let urls: [URL]
    @State private var kindCounts: [FileFlags.KindCount] = []
    @State private var tagText = ""
    @State private var pendingChange: Change?
    @State private var isWorking = false
    @State private var failures: [String] = []
    @State private var completedMessage: String?
    @State private var task: Task<Void, Never>?

    private enum Change: Equatable {
        case lock, unlock, addTags([String])

        var title: String {
            switch self {
            case .lock: String(localized: "Lock All")
            case .unlock: String(localized: "Unlock All")
            case .addTags: String(localized: "Add Tags")
            }
        }
    }

    var body: some View {
        if !kindCounts.isEmpty {
            Section(String(localized: "Kinds")) {
                ForEach(kindCounts, id: \.kind) { entry in
                    LabeledContent(entry.kind, value: entry.count.formatted())
                }
            }
        }
        Section(String(localized: "Change All")) {
            HStack {
                Button(Change.lock.title, systemImage: "lock") { request(.lock) }
                Button(Change.unlock.title, systemImage: "lock.open") { request(.unlock) }
            }
            .disabled(isWorking)
            HStack {
                TextField(String(localized: "Tags"), text: $tagText, prompt: Text("Tags to add, separated by commas"))
                    .labelsHidden()
                    .onSubmit(requestTags)
                Button(Change.addTags([]).title, action: requestTags)
                    .disabled(isWorking || FileTags.parse(tagText).isEmpty)
            }
            if isWorking {
                HStack {
                    ProgressView().controlSize(.small)
                    Spacer()
                    Button(String(localized: "Cancel")) { task?.cancel() }
                }
            }
            if let completedMessage {
                Label(completedMessage, systemImage: "checkmark.circle").foregroundStyle(.secondary)
            }
            ForEach(failures, id: \.self) { failure in
                Label(failure, systemImage: "exclamationmark.triangle").foregroundStyle(.red)
            }
        }
        .task(id: urls) { kindCounts = await FileFlags.kindCounts(of: urls) }
        .onDisappear { task?.cancel() }
        .confirmationDialog(
            String(format: String(localized: "Change %lld items?"), Int64(urls.count)),
            isPresented: Binding(get: { pendingChange != nil }, set: { if !$0 { pendingChange = nil } }),
            titleVisibility: .visible, presenting: pendingChange
        ) { change in
            Button(change.title) { apply(change) }
            Button(String(localized: "Cancel"), role: .cancel) {}
        } message: { change in
            switch change {
            case .lock: Text("Locked items cannot be changed, renamed or moved to the Trash until they are unlocked.")
            case .unlock: Text("Unlocked items can be changed and deleted again.")
            case .addTags(let tags): Text(String(format: String(localized: "Adds “%@” to every item."), tags.joined(separator: ", ")))
            }
        }
    }

    private func requestTags() {
        let tags = FileTags.parse(tagText)
        guard !tags.isEmpty, !isWorking else { return }
        request(.addTags(tags))
    }

    private func request(_ change: Change) {
        if FileFlags.needsConfirmation(itemCount: urls.count) {
            pendingChange = change
        } else {
            apply(change)
        }
    }

    private func apply(_ change: Change) {
        let urls = urls
        isWorking = true
        failures = []
        completedMessage = nil
        task = Task {
            let result: [String]
            switch change {
            case .lock: result = await FileFlags.setLocked(true, on: urls)
            case .unlock: result = await FileFlags.setLocked(false, on: urls)
            case .addTags(let tags): result = await FileFlags.addTags(tags, to: urls)
            }
            for failure in result { Log.fileOperations.error("\(failure, privacy: .private)") }
            failures = result
            isWorking = false
            if Task.isCancelled {
                completedMessage = String(localized: "Stopped before all items were changed.")
            } else if result.isEmpty {
                completedMessage = String(localized: "Done.")
                if case .addTags = change { tagText = "" }
            }
        }
    }
}
