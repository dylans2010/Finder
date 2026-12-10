import SwiftUI

/// Item counts and the progress of running file operations.
struct StatusBar: View {
    let model: FileExplorerModel

    var body: some View {
        HStack(spacing: 12) {
            Text("\(model.displayed.count) items")
            if model.searchIsTruncated {
                Text("First 500 results — refine your search")
            }
            if !model.selection.isEmpty {
                Text("\(model.selection.count) selected")
            }
            Spacer()
            if model.isSearching {
                ProgressView().controlSize(.small)
                    .accessibilityLabel(String(localized: "Searching"))
            }
            if model.isCompressing {
                ProgressView().controlSize(.small)
                Text("Creating archive…")
                cancelButton(action: model.cancelCompression)
            }
            if model.isTransferring {
                ProgressView(value: Double(model.transferCompleted), total: Double(max(model.transferTotal, 1)))
                    .frame(width: 80)
                Text("Transferring \(model.transferCompleted) of \(model.transferTotal)")
                    .monospacedDigit()
                cancelButton(action: model.cancelTransfer)
            }
        }
        .font(.callout)
        .foregroundStyle(.secondary)
        .padding(.horizontal, 12)
        .frame(height: 26)
        .background(.bar)
        .overlay(alignment: .top) { Divider() }
        .accessibilityElement(children: .contain)
    }

    private func cancelButton(action: @escaping () -> Void) -> some View {
        Button(String(localized: "Cancel"), systemImage: "xmark.circle.fill", action: action)
            .labelStyle(.iconOnly)
            .buttonStyle(.borderless)
            .help(String(localized: "Cancel"))
    }
}
