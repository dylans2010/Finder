import SwiftUI

/// Asks what to do with items whose names already exist in the destination.
/// Replace moves the existing item to the Trash first; nothing is deleted.
struct TransferConflictView: View {
    let session: BrowserSession
    let request: TransferConflictRequest
    @Environment(\.dismiss) private var dismiss
    @State private var policies: [URL: ConflictPolicy] = [:]
    @State private var appliesToAll = true
    @State private var policyForAll = ConflictPolicy.keepBoth

    var body: some View {
        let conflicts = request.conflicts
        VStack(alignment: .leading, spacing: 12) {
            Text(conflicts.count == 1
                 ? String(format: String(localized: "An item named “%@” already exists in this location."), conflicts[0].source.lastPathComponent)
                 : String(format: String(localized: "%lld items already exist in this location."), Int64(conflicts.count)))
                .font(.headline)
            Table(conflicts) {
                TableColumn(String(localized: "Name")) { conflict in
                    Label(conflict.source.lastPathComponent, systemImage: conflict.existingIsDirectory ? "folder" : "doc")
                        .lineLimit(1).truncationMode(.middle)
                }
                TableColumn(String(localized: "Existing")) { conflict in
                    Text(summary(size: conflict.existingSize, date: conflict.existingDate, isDirectory: conflict.existingIsDirectory))
                        .foregroundStyle(.secondary)
                }
                TableColumn(String(localized: "Incoming")) { conflict in
                    Text(summary(size: conflict.sourceSize, date: conflict.sourceDate, isDirectory: false))
                        .foregroundStyle(.secondary)
                }
                TableColumn(String(localized: "Action")) { conflict in
                    Picker(String(localized: "Action"), selection: binding(for: conflict.source)) {
                        ForEach(ConflictPolicy.allCases) { Text($0.title).tag($0) }
                    }
                    .labelsHidden()
                    .disabled(appliesToAll)
                }
                .width(min: 110, ideal: 120)
            }
            .frame(height: min(CGFloat(conflicts.count) * 26 + 32, 260))
            HStack {
                Toggle(String(localized: "Apply to all"), isOn: $appliesToAll)
                Picker(String(localized: "Action for All Items"), selection: $policyForAll) {
                    ForEach(ConflictPolicy.allCases) { Text($0.title).tag($0) }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .fixedSize()
                .disabled(!appliesToAll)
            }
            Text("Replace moves the existing item to the Trash before the new one takes its place.")
                .font(.callout).foregroundStyle(.secondary)
            HStack {
                Spacer()
                Button(String(localized: "Cancel Transfer"), role: .cancel) { finish(nil) }
                    .keyboardShortcut(.cancelAction)
                Button(String(localized: "Continue")) { finish(chosenPolicies) }
                    .primaryActionButtonStyle()
                    .keyboardShortcut(.defaultAction)
            }
        }
        .padding(16)
        .frame(width: 620)
        .onDisappear {
            // Dismissed some other way: don't leave the transfer waiting.
            if !request.isAnswered { session.finishConflicts(request, with: nil) }
        }
    }

    private var chosenPolicies: [URL: ConflictPolicy] {
        Dictionary(uniqueKeysWithValues: request.conflicts.map {
            ($0.source, appliesToAll ? policyForAll : policies[$0.source] ?? .keepBoth)
        })
    }

    private func binding(for source: URL) -> Binding<ConflictPolicy> {
        Binding(get: { appliesToAll ? policyForAll : policies[source] ?? .keepBoth },
                set: { policies[source] = $0 })
    }

    private func finish(_ chosen: [URL: ConflictPolicy]?) {
        session.finishConflicts(request, with: chosen)
        dismiss()
    }

    private func summary(size: Int64?, date: Date?, isDirectory: Bool) -> String {
        var parts: [String] = []
        if !isDirectory, let size { parts.append(ByteCountFormatter.string(fromByteCount: size, countStyle: .file)) }
        if let date { parts.append(date.formatted(date: .abbreviated, time: .shortened)) }
        return parts.isEmpty ? "—" : parts.joined(separator: ", ")
    }
}
