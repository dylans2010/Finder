import SwiftUI

/// Item counts and the progress of running file operations.
struct StatusBar: View {
    let model: FileExplorerModel

    var body: some View {
        HStack(spacing: 10) {
            if let failure = model.loadFailure {
                Text(failure.title)
            } else {
                Text("\(model.displayed.count) items")
                if model.searchIsTruncated {
                    Text("First 500 results — refine your search")
                }
                if !model.selection.isEmpty {
                    Text("\(model.selection.count) selected")
                }
            }
            Spacer()
            if model.isSearching {
                ProgressView().controlSize(.mini)
                    .accessibilityLabel(String(localized: "Searching"))
            }
            if model.isCompressing {
                ProgressView().controlSize(.mini)
                Text("Creating archive…")
                cancelButton(action: model.cancelCompression)
            }
            if model.isTransferring {
                ProgressView(value: Double(model.transferCompleted), total: Double(max(model.transferTotal, 1)))
                    .controlSize(.small)
                    .frame(width: 80)
                Text("Transferring \(model.transferCompleted) of \(model.transferTotal)")
                    .monospacedDigit()
                cancelButton(action: model.cancelTransfer)
            }
            if model.queuedTransferCount > 0 {
                Text("\(model.queuedTransferCount) queued")
                    .monospacedDigit()
                Button(String(localized: "Clear Transfer Queue"), systemImage: "list.bullet.rectangle.portrait", action: model.clearTransferQueue)
                    .labelStyle(.iconOnly)
                    .buttonStyle(.borderless)
                    .controlSize(.small)
                    .help(String(localized: "Clear Transfer Queue"))
            }
        }
        .font(.caption)
        .foregroundStyle(.secondary)
        .padding(.horizontal, 10)
        .frame(height: 20)
        .accessibilityElement(children: .contain)
    }

    private func cancelButton(action: @escaping () -> Void) -> some View {
        Button(String(localized: "Cancel"), systemImage: "xmark.circle.fill", action: action)
            .labelStyle(.iconOnly)
            .buttonStyle(.borderless)
            .controlSize(.small)
            .help(String(localized: "Cancel"))
    }
}
