import OSLog
import AppKit
import OSLog
import Observation

/// A dialog the browser window is asking the user to answer.
enum BrowserDialog {
    case newFolder
    case newFile
    case confirmTrash([FileItem])
    case confirmPermanentDelete([FileItem])
}

/// One browser window: its model plus the presentation requests (dialogs, inline
/// rename, path editing) that menus, the toolbar and the file list all funnel
/// through. Keeping these per window means a command never leaks into another one.
@Observable
final class BrowserSession {
    let model: FileExplorerModel
    let extensions: ExtensionStore
    let folderAccess: FolderAccessStore
    let favorites: FavoriteFolders
    let templates: FileTemplateStore
    let smartFolders: SmartFolderStore
    let folderCustomizations: FolderCustomizationStore
    @ObservationIgnored let router: WindowRouter
    @ObservationIgnored let defaults: UserDefaults

    var dialog: BrowserDialog? {
        didSet { if let dialog { lastDialog = dialog } }
    }
    /// The most recent dialog. Alerts read their content from here because SwiftUI
    /// clears `dialog` on dismissal, which can precede the button's action.
    private(set) var lastDialog: BrowserDialog?
    var newItemName = ""
    /// The item whose name the file list should start editing.
    var renameRequest: URL?
    var isEditingPath = false
    var isSearchPresented = false
    var isInspectorPresented = false
    var isShowingGoToFolder = false
    var isShowingCommandPalette = false
    var isShowingBatchRename = false
    var isShowingCleanup = false
    var isShowingTags = false
    var isShowingOrganize = false
    var isShowingRenameTab = false
    /// The smart folder being created or edited, if the editor is open.
    var editingSmartFolder: SmartFolder?
    /// A user-chosen tab title; nil shows the folder name.
    var customTabTitle: String? {
        didSet { window?.tab.title = customTabTitle }
    }
    var isShowingCompare = false
    var intelligenceSheet: IntelligenceSheet?
    var folderToolsSheet: FolderToolsSheet?
    /// Mirrors the View ▸ Calculate Folder Sizes preference.
    var calculatesFolderSizes = false
    var isShowingSyncFolder = false
    /// Name conflicts the current transfer is waiting for the user to resolve.
    var transferConflictRequest: TransferConflictRequest?
    @ObservationIgnored var openOperationHistory: (() -> Void)?
    /// Per window (and so per tab); new windows start in the preferred mode.
    var viewMode = BrowserViewMode.preferred
    /// The split view's state, shared with its second pane's session.
    var splitView = SplitViewState()
    /// Set by the window's view: SwiftUI's window-opening actions exist only there.
    @ObservationIgnored var openBrowserWindow: (() -> Void)?
    @ObservationIgnored var openInfoWindow: ((InfoTarget) -> Void)?
    /// The file list, so commands can hand it keyboard focus (Quick Look needs it).
    @ObservationIgnored weak var fileListView: NSView?
    @ObservationIgnored weak var window: NSWindow?

    init(services: AppServices) {
        model = FileExplorerModel(recents: services.recents, permissions: services.permissions,
                                  preferences: services.defaults, operations: services.operationHistory)
        extensions = services.extensions
        folderAccess = services.folderAccess
        favorites = services.favorites
        templates = services.templates
        smartFolders = services.smartFolders
        folderCustomizations = services.folderCustomizations
        router = services.router
        defaults = services.defaults
        model.conflictResolver = { [weak self] conflicts in await self?.resolveConflicts(conflicts) }
    }

    var selectedItems: [FileItem] { model.selectedItems }

    // MARK: Requests

    func requestNewItem(folder: Bool) {
        newItemName = folder ? String(localized: "New Folder") : String(localized: "Untitled.txt")
        dialog = folder ? .newFolder : .newFile
    }

    func requestRename() {
        guard model.selection.count == 1, let url = model.selection.first else { return }
        renameRequest = url
    }

    /// Applies an inline rename. `displayName` is what the user typed.
    func commitRename(of url: URL, to displayName: String) {
        let name = FileItem.fileName(fromDisplayName: displayName.trimmingCharacters(in: .whitespaces))
        guard !name.isEmpty, let item = model.displayed.first(where: { $0.url == url }) else { return }
        model.rename(item, to: name)
    }

    func requestTrash(_ items: [FileItem], confirming: Bool) {
        guard !items.isEmpty else { return }
        if confirming { dialog = .confirmTrash(items) } else { model.delete(items) }
    }

    func requestPermanentDelete(_ items: [FileItem]) {
        guard !items.isEmpty else { return }
        dialog = .confirmPermanentDelete(items)
    }

    // MARK: Actions

    /// Lets the user authorize the current folder (or pick another) in the open
    /// panel, then shows whatever they chose.
    func grantAccessToCurrentFolder() {
        Task {
            guard let url = await folderAccess.requestAccess(startingAt: model.currentURL, in: window) else { return }
            if !model.navigate(to: url.path) { model.report(String(localized: "Folder Unavailable")) }
            model.reload()
        }
    }

    func open(_ items: [FileItem]) {
        if items.count == 1 {
            openSingle(items[0])
        } else {
            // Several folders cannot be shown in one window; open the files.
            for item in items where !item.isDirectory { model.open(item) }
        }
    }

    func airDrop(_ items: [FileItem]) {
        guard let service = NSSharingService(named: .sendViaAirDrop) else {
            model.report(String(localized: "AirDrop is not available."))
            return
        }
        service.perform(withItems: items.map(\.url))
    }

    func run(_ command: String, named name: String, on paths: [String]) {
        for path in paths {
            Task {
                do { try await ExtensionRunner.run(command, path: path) }
                catch {
                    Log.extensions.error("Extension \(name, privacy: .public) failed: \(error.localizedDescription)")
                    model.report("\(name): \(error.localizedDescription)")
                }
            }
        }
    }

    /// Extension actions applicable to `items`, or to the folder background when empty.
    func extensionActions(for items: [FileItem]) -> [WFAction] {
        guard let first = items.first else {
            return extensions.actions.filter { $0.matchesContext(.background) }
        }
        return extensions.actions.filter {
            $0.matches(ext: first.url.pathExtension, context: first.isDirectory ? .folder : .file)
        }
    }

    /// Activates the toolbar search field.
    func focusSearch() {
        isSearchPresented = true
    }
}
