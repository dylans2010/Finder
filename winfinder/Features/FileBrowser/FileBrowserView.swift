import SwiftUI

/// The detail column: path bar, file list and status bar, plus the window's dialogs.
struct FileBrowserView: View {
    @Bindable var session: BrowserSession
    private var model: FileExplorerModel { session.model }

    var body: some View {
        VStack(spacing: 0) {
            PathBar(session: session)
            Divider()
            FileTableView(session: session)
                .overlay { emptyState }
            StatusBar(model: model)
        }
        .alert(newItemTitle, isPresented: isPresenting(\.isNewItem)) {
            TextField(newItemTitle, text: $session.newItemName)
            Button(String(localized: "Create")) { createItem() }
                .disabled(session.newItemName.trimmingCharacters(in: .whitespaces).isEmpty)
            Button(String(localized: "Cancel"), role: .cancel) {}
        } message: {
            Text(isNewFolder ? String(localized: "Folder name:") : String(localized: "File name:"))
        }
        .confirmationDialog(trashTitle, isPresented: isPresenting(\.isTrash), titleVisibility: .visible) {
            Button(String(localized: "Move to Trash")) { model.delete(pendingItems) }
            Button(String(localized: "Cancel"), role: .cancel) {}
        }
        .alert(deleteTitle, isPresented: isPresenting(\.isPermanentDelete)) {
            Button(String(localized: "Delete"), role: .destructive) { model.deletePermanently(pendingItems) }
            Button(String(localized: "Cancel"), role: .cancel) {}
        } message: {
            Text("This operation cannot be undone.")
        }
        .alert(String(localized: "Operation failed"), isPresented: Binding(
            get: { model.operationError != nil },
            set: { if !$0 { model.operationError = nil } }
        )) {
            Button("OK") { model.operationError = nil }
        } message: {
            Text(model.operationError ?? "")
        }
    }

    // MARK: Empty states

    @ViewBuilder
    private var emptyState: some View {
        if !model.displayed.isEmpty {
            EmptyView()
        } else if let error = model.loadError {
            ContentUnavailableView(String(localized: "Folder Unavailable"), systemImage: "exclamationmark.triangle",
                                   description: Text(error))
                .allowsHitTesting(false)
        } else if model.isLoading || model.isSearching {
            ProgressView().controlSize(.small)
        } else if model.isShowingSearchResults {
            ContentUnavailableView.search(text: model.searchText)
                .allowsHitTesting(false)
        } else {
            ContentUnavailableView(String(localized: "Empty Folder"), systemImage: "folder")
                .allowsHitTesting(false)
        }
    }

    // MARK: Dialog state

    private func isPresenting(_ kind: KeyPath<BrowserDialog, Bool>) -> Binding<Bool> {
        Binding(
            get: { session.dialog?[keyPath: kind] == true },
            set: { if !$0, session.dialog?[keyPath: kind] == true { session.dialog = nil } }
        )
    }

    private var isNewFolder: Bool {
        if case .newFolder = session.lastDialog { true } else { false }
    }

    private var newItemTitle: String {
        isNewFolder ? String(localized: "New Folder") : String(localized: "New File")
    }

    private var pendingItems: [FileItem] { session.lastDialog?.items ?? [] }

    private var pendingLabel: String {
        let items = pendingItems
        return items.count == 1
            ? "“\(items[0].displayName)”"
            : String(format: String(localized: "%lld items"), Int64(items.count))
    }

    private var trashTitle: String {
        String(format: String(localized: "Move %@ to Trash?"), pendingLabel)
    }

    private var deleteTitle: String {
        String(format: String(localized: "Permanently delete %@?"), pendingLabel)
    }

    private func createItem() {
        let name = session.newItemName.trimmingCharacters(in: .whitespaces)
        if isNewFolder { model.createFolder(named: name) } else { model.createFile(named: name) }
    }
}

private extension BrowserDialog {
    var isNewItem: Bool {
        switch self {
        case .newFolder, .newFile: true
        default: false
        }
    }

    var isTrash: Bool {
        if case .confirmTrash = self { true } else { false }
    }

    var isPermanentDelete: Bool {
        if case .confirmPermanentDelete = self { true } else { false }
    }

    var items: [FileItem] {
        switch self {
        case .confirmTrash(let items), .confirmPermanentDelete(let items): items
        default: []
        }
    }
}
