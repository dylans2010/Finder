import SwiftUI

/// The intelligence suggestions the user applied, newest first.
struct IntelligenceHistoryView: View {
    let history: IntelligenceHistory
    @Environment(\.dismiss) private var dismiss
    @State private var isConfirmingClear = false

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Intelligence History").font(.headline)
            if history.entries.isEmpty {
                Text("Suggestions you apply are listed here.")
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                List(history.entries) { entry in
                    VStack(alignment: .leading, spacing: 2) {
                        HStack {
                            Label(Self.title(for: entry), systemImage: Self.symbol(for: entry))
                            Spacer()
                            Text(entry.date, format: .dateTime.day().month().year().hour().minute())
                                .foregroundStyle(.secondary)
                        }
                        ForEach(Self.details(for: entry), id: \.self) { line in
                            Text(line).font(.callout).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
                        }
                        Text((entry.folderPath as NSString).abbreviatingWithTildeInPath)
                            .font(.caption).foregroundStyle(.tertiary).lineLimit(1).truncationMode(.head)
                    }
                }
            }
            HStack {
                Text(String(format: String(localized: "The last %lld actions are kept."), Int64(IntelligenceHistory.limit)))
                    .font(.callout).foregroundStyle(.secondary)
                Spacer()
                Button(String(localized: "Clear…"), role: .destructive) { isConfirmingClear = true }
                    .disabled(history.entries.isEmpty)
                Button(String(localized: "Done")) { dismiss() }
                    .keyboardShortcut(.defaultAction)
                    .primaryActionButtonStyle()
            }
        }
        .padding(16)
        .frame(width: 520, height: 420)
        .confirmationDialog(String(localized: "Clear the intelligence history?"), isPresented: $isConfirmingClear) {
            Button(String(localized: "Clear History"), role: .destructive) { history.clear() }
        } message: {
            Text("Your files are not changed.")
        }
    }

    static func title(for entry: IntelligenceHistoryEntry) -> String {
        switch entry.action {
        case .rename: String(localized: "Renamed by Suggestion")
        case .addTags: String(localized: "Added Suggested Tags")
        case .batchRename: String(format: String(localized: "Renamed %lld Items by Suggestion"), Int64(entry.renames.count))
        }
    }

    static func symbol(for entry: IntelligenceHistoryEntry) -> String {
        switch entry.action {
        case .rename, .batchRename: "pencil"
        case .addTags: "tag"
        }
    }

    static func details(for entry: IntelligenceHistoryEntry) -> [String] {
        switch entry.action {
        case .rename, .batchRename:
            entry.renames.map { "\($0.oldName) → \($0.newName)" }
        case .addTags:
            ["\(entry.fileName ?? ""): \(entry.tags.joined(separator: ", "))"]
        }
    }
}
