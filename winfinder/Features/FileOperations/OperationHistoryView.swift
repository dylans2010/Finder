import SwiftUI

/// The log of recent file operations, newest first.
struct OperationHistoryView: View {
    let history: OperationHistory
    @State private var selection: OperationLogEntry.ID?
    @State private var isConfirmingClear = false

    var body: some View {
        let entries = Array(history.entries.reversed())
        VStack(spacing: 0) {
            if entries.isEmpty {
                ContentUnavailableView(String(localized: "No File Operations"), systemImage: "clock.arrow.circlepath",
                                       description: Text("Renames, moves, copies and other file operations appear here."))
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                HSplitView {
                    Table(entries, selection: $selection) {
                        TableColumn(String(localized: "Time")) { entry in
                            Text(entry.date.formatted(date: .abbreviated, time: .standard)).monospacedDigit()
                        }
                        .width(min: 120, ideal: 150)
                        TableColumn(String(localized: "Operation")) { entry in
                            Label(entry.title, systemImage: entry.kind.symbol).lineLimit(1)
                        }
                        TableColumn(String(localized: "Result")) { entry in
                            if entry.succeeded {
                                Text("Done").foregroundStyle(.secondary)
                            } else {
                                Label(String(format: String(localized: "%lld errors"), Int64(entry.errors.count)),
                                      systemImage: "exclamationmark.triangle.fill")
                                    .foregroundStyle(.red)
                            }
                        }
                        .width(min: 70, ideal: 90)
                    }
                    .frame(minWidth: 380)
                    detail(entries.first { $0.id == selection })
                        .frame(minWidth: 220, maxWidth: .infinity, maxHeight: .infinity)
                }
            }
            Divider()
            HStack {
                Text("\(history.entries.count) operations").foregroundStyle(.secondary)
                Text("Permanent deletions are listed but can’t be undone.").foregroundStyle(.secondary)
                Spacer()
                Button(String(localized: "Clear…")) { isConfirmingClear = true }
                    .disabled(history.entries.isEmpty)
            }
            .font(.callout)
            .padding(8)
        }
        .frame(minWidth: 620, minHeight: 320)
        .confirmationDialog(String(localized: "Clear the operation history?"), isPresented: $isConfirmingClear) {
            Button(String(localized: "Clear"), role: .destructive) { history.clearLog() }
            Button(String(localized: "Cancel"), role: .cancel) {}
        } message: {
            Text("Undo is not affected; only this list is cleared.")
        }
    }

    @ViewBuilder
    private func detail(_ entry: OperationLogEntry?) -> some View {
        if let entry {
            List {
                Section(String(localized: "Items")) {
                    ForEach(Array(entry.paths.enumerated()), id: \.offset) { _, path in
                        Text(path).lineLimit(2).truncationMode(.middle).textSelection(.enabled)
                    }
                }
                if !entry.errors.isEmpty {
                    Section(String(localized: "Errors")) {
                        ForEach(Array(entry.errors.enumerated()), id: \.offset) { _, error in
                            Text(error).foregroundStyle(.red).textSelection(.enabled)
                        }
                    }
                }
            }
            .listStyle(.inset)
        } else {
            Text("Select an operation to see its items.")
                .foregroundStyle(.secondary)
        }
    }
}
