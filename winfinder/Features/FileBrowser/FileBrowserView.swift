import SwiftUI

/// The detail column: path bar, file list and status bar, plus the window's dialogs.
struct FileBrowserView: View {
    @Bindable var session: BrowserSession
    /// False in the split view's second pane, which shows its path in its own header.
    var allowsPathBar = true
    @AppStorage(PreferenceKey.showPathBar) private var showPathBar = true
    @AppStorage(PreferenceKey.showStatusBar) private var showStatusBar = true
    private var model: FileExplorerModel { session.model }

    var body: some View {
        VStack(spacing: 0) {
            if showPathBar && allowsPathBar {
                PathBar(session: session)
                Divider()
            }
            if let failure = model.loadFailure {
                // No table here: an unreadable folder must not look like an empty one.
                FolderFailureView(failure: failure, session: session)
            } else {
                Group {
                    switch session.viewMode {
                    case .list: FileTableView(session: session)
                    case .icons: FileIconGridView(session: session)
                    case .columns:
                        // Search results and smart folders are flat lists, not a hierarchy.
                        if model.isShowingSearchResults || model.smartFolder != nil {
                            FileTableView(session: session)
                        } else {
                            ColumnBrowserView(session: session)
                        }
                    case .gallery: FileGalleryView(session: session)
                    }
                }
                // Columns show each folder's own state; the focused one may legitimately be empty.
                .overlay { if session.viewMode != .columns || model.isShowingSearchResults || model.smartFolder != nil { emptyState } }
            }
            if showStatusBar {
                Divider()
                StatusBar(model: model)
            }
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

/// Shown in place of the file list when the folder cannot be read. Each kind of
/// failure offers only the recovery actions that can actually resolve it.
private struct FolderFailureView: View {
    let failure: FolderLoadFailure
    let session: BrowserSession

    private var model: FileExplorerModel { session.model }

    var body: some View {
        ContentUnavailableView {
            Label(failure.title, systemImage: symbol)
        } description: {
            Text(failure.explanation)
        } actions: {
            switch failure {
            case .privacyDenied:
                Button(String(localized: "Grant Access…"), action: session.grantAccessToCurrentFolder)
                    .primaryActionButtonStyle()
                Button(String(localized: "Open System Settings")) { PrivacySettings.filesAndFolders.open() }
                Button(String(localized: "Try Again"), action: model.reload)
            case .permissionDenied, .volumeUnavailable:
                Button(String(localized: "Try Again"), action: model.reload)
                Button(String(localized: "Choose Another Folder…"), action: session.grantAccessToCurrentFolder)
            case .notFound:
                Button(String(localized: "Enclosing Folder"), action: model.navigateUp)
                Button(String(localized: "Try Again"), action: model.reload)
            case .other:
                Button(String(localized: "Try Again"), action: model.reload)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var symbol: String {
        switch failure {
        case .privacyDenied, .permissionDenied: "lock"
        case .notFound: "questionmark.folder"
        case .volumeUnavailable: "externaldrive.badge.exclamationmark"
        case .other: "exclamationmark.triangle"
        }
    }
}
