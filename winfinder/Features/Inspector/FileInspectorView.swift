import SwiftUI

/// The trailing inspector: follows the selection, or describes the current folder
/// when nothing is selected.
struct FileInspectorView: View {
    let session: BrowserSession

    var body: some View {
        let items = session.selectedItems
        Form {
            if items.count > 1 {
                Section {
                    LabeledContent(String(localized: "Selected"), value: String(format: String(localized: "%lld items"), Int64(items.count)))
                    LabeledContent(String(localized: "Size"),
                                   value: ByteCountFormatter.string(fromByteCount: items.filter { !$0.isDirectory }.reduce(0) { $0 + $1.size },
                                                                    countStyle: .file))
                } footer: {
                    Text("Folder contents are not included in the size.")
                }
            } else {
                FileInfoSections(url: items.first?.url ?? session.model.currentURL)
            }
        }
        .formStyle(.grouped)
        .controlSize(.small)
    }
}

/// The content of a Get Info window.
struct GetInfoView: View {
    let url: URL

    var body: some View {
        Form {
            FileInfoSections(url: url)
        }
        .formStyle(.grouped)
        .frame(width: 340)
        .frame(minHeight: 420)
        .navigationTitle(String(format: String(localized: "%@ Info"), FileManager.default.displayName(atPath: url.path)))
    }
}
