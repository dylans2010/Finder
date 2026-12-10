import SwiftUI

/// The window toolbar. Items use the system toolbar appearance (Liquid Glass on
/// macOS 26 and later) and collapse into the native overflow menu when space is short.
struct BrowserToolbar: ToolbarContent {
    let session: BrowserSession
    @Environment(\.openSettings) private var openSettings

    private var model: FileExplorerModel { session.model }

    var body: some ToolbarContent {
        ToolbarItemGroup(placement: .navigation) {
            Button(String(localized: "Back"), systemImage: "chevron.left", action: model.navigateBack)
                .disabled(!model.canGoBack)
                .help(String(localized: "Go back"))
            Button(String(localized: "Forward"), systemImage: "chevron.right", action: model.navigateForward)
                .disabled(!model.canGoForward)
                .help(String(localized: "Go forward"))
        }
        ToolbarItem(placement: .navigation) {
            Button(String(localized: "Enclosing Folder"), systemImage: "arrow.up", action: model.navigateUp)
                .disabled(!model.canGoUp)
                .help(String(localized: "Go to the enclosing folder"))
        }

        ToolbarItemGroup {
            Button(String(localized: "New Folder"), systemImage: "folder.badge.plus") {
                session.requestNewItem(folder: true)
            }
            .help(String(localized: "Create a new folder"))
            Button(String(localized: "New File"), systemImage: "doc.badge.plus") {
                session.requestNewItem(folder: false)
            }
            .help(String(localized: "Create a new file"))
        }

        ToolbarItem {
            sortMenu
        }
        ToolbarItem {
            Button(String(localized: "Refresh"), systemImage: "arrow.clockwise", action: model.reload)
                .help(String(localized: "Reload this folder"))
        }
        ToolbarItem {
            actionsMenu
        }
    }

    private var sortMenu: some View {
        @Bindable var model = model
        return Menu {
            Picker(String(localized: "Sort By"), selection: $model.sort.key) {
                Text("Name").tag(FileSort.Key.name)
                Text("Date Modified").tag(FileSort.Key.dateModified)
                Text("Size").tag(FileSort.Key.size)
            }
            .pickerStyle(.inline)
            Picker(String(localized: "Order"), selection: $model.sort.ascending) {
                Text("Ascending").tag(true)
                Text("Descending").tag(false)
            }
            .pickerStyle(.inline)
        } label: {
            Label(String(localized: "Sort"), systemImage: "arrow.up.arrow.down")
        }
        .help(String(localized: "Change the sort order"))
    }

    private var actionsMenu: some View {
        let items = session.selectedItems
        let extensionActions = session.extensionActions(for: items)
        return Menu {
            Button(String(localized: "Open"), systemImage: "arrow.up.forward.app") { session.open(items) }
                .disabled(items.isEmpty)
            Button(String(localized: "AirDrop"), systemImage: "dot.radiowaves.left.and.right") { session.airDrop(items) }
                .disabled(items.isEmpty)
            Divider()
            Button(String(localized: "Copy"), systemImage: "doc.on.doc") { model.copy(items) }
                .disabled(items.isEmpty)
            Button(String(localized: "Cut"), systemImage: "scissors") { model.cut(items) }
                .disabled(items.isEmpty)
            Button(String(localized: "Paste"), systemImage: "doc.on.clipboard") { model.paste() }
                .disabled(model.isTransferring)
            Divider()
            Button(String(localized: "Rename"), systemImage: "pencil", action: session.requestRename)
                .disabled(items.count != 1)
            Button(String(localized: "Compress to ZIP"), systemImage: "archivebox") { model.compress(items) }
                .disabled(items.isEmpty || model.isCompressing)
            Button(String(localized: "Move to Trash"), systemImage: "trash", role: .destructive) {
                session.requestTrash(items, confirming: true)
            }
            .disabled(items.isEmpty)
            if !extensionActions.isEmpty {
                Divider()
                ExtensionMenuItems(actions: extensionActions,
                                   paths: items.isEmpty ? [model.currentPath] : items.map(\.url.path),
                                   session: session)
            }
            Divider()
            Button(String(localized: "Manage Extensions…"), systemImage: "puzzlepiece.extension") {
                SettingsTab.select(.extensions)
                openSettings()
            }
        } label: {
            Label(String(localized: "Actions"), systemImage: "ellipsis.circle")
        }
        .help(String(localized: "Actions for the selected items"))
    }
}
