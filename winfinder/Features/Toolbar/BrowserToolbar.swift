import SwiftUI

/// The window toolbar. It is a native customizable toolbar: View ▸ Customize
/// Toolbar… lets the user add, remove and reorder these items, and the system
/// persists the arrangement. Buttons run commands from `CommandRegistry`.
struct BrowserToolbar: CustomizableToolbarContent {
    let session: BrowserSession
    @Environment(\.openSettings) private var openSettings
    @AppStorage(PreferenceKey.showHiddenFiles) private var showHiddenFiles = false

    private var model: FileExplorerModel { session.model }

    var body: some CustomizableToolbarContent {
        // Shown by default.
        ToolbarItem(id: "back", placement: .navigation) { commandButton("go.back") }
        ToolbarItem(id: "forward", placement: .navigation) { commandButton("go.forward") }
        ToolbarItem(id: "up", placement: .navigation) { commandButton("go.up") }
        ToolbarItem(id: "new") { newMenu }
        ToolbarItem(id: "sort") { sortMenu }
        ToolbarItem(id: "actions") { actionsMenu }
        ToolbarItem(id: "inspector") { commandButton("view.inspector") }

        // Available in Customize Toolbar….
        Group {
            ToolbarItem(id: "newTab", showsByDefault: false) { commandButton("file.newTab") }
            ToolbarItem(id: "newFolder", showsByDefault: false) { commandButton("file.newFolder") }
            ToolbarItem(id: "newFile", showsByDefault: false) { commandButton("file.newFile") }
            ToolbarItem(id: "goToFolder", showsByDefault: false) { commandButton("go.folder") }
            ToolbarItem(id: "refresh", showsByDefault: false) { commandButton("view.refresh") }
            ToolbarItem(id: "quickLook", showsByDefault: false) { commandButton("file.quickLook") }
            ToolbarItem(id: "getInfo", showsByDefault: false) { commandButton("file.getInfo") }
        }
        Group {
            ToolbarItem(id: "duplicate", showsByDefault: false) { commandButton("file.duplicate") }
            ToolbarItem(id: "rename", showsByDefault: false) { commandButton("file.rename") }
            ToolbarItem(id: "trash", showsByDefault: false) { commandButton("file.trash") }
            ToolbarItem(id: "copyPath", showsByDefault: false) { commandButton("edit.copyPath") }
            ToolbarItem(id: "terminal", showsByDefault: false) { commandButton("tools.terminal") }
            ToolbarItem(id: "commandPalette", showsByDefault: false) { commandButton("tools.commandPalette") }
            ToolbarItem(id: "hiddenFiles", showsByDefault: false) {
                Toggle(String(localized: "Show Hidden Files"), systemImage: "eye.slash", isOn: $showHiddenFiles)
                    .help(String(localized: "Show Hidden Files"))
            }
        }
    }

    @ViewBuilder
    private func commandButton(_ id: String) -> some View {
        if let command = CommandRegistry.command(id) {
            Button(command.title, systemImage: command.symbol) { CommandRegistry.run(command, in: session) }
                .disabled(!command.isEnabled(session))
                .help(command.shortcutDescription.map { "\(command.title) (\($0))" } ?? command.title)
        }
    }

    private var newMenu: some View {
        Menu {
            Button(String(localized: "New Folder"), systemImage: "folder.badge.plus") { session.requestNewItem(folder: true) }
            Button(String(localized: "New File"), systemImage: "doc.badge.plus") { session.requestNewItem(folder: false) }
            Menu(String(localized: "New File from Template")) { TemplateMenuItems(session: session) }
        } label: {
            Label(String(localized: "New"), systemImage: "plus")
        }
        .help(String(localized: "Create a new folder or file"))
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
            CommandMenuItems(ids: [
                "file.open", "file.openInNewTab", "file.quickLook", "file.getInfo", "",
                "file.duplicate", "file.rename", "edit.copyPath", "",
                "file.compress", "file.extract", "file.trash", "",
                "tools.terminal", "tools.favorite",
            ], session: session)
            if !extensionActions.isEmpty {
                Divider()
                ExtensionMenuItems(actions: extensionActions,
                                   paths: items.isEmpty ? [model.currentPath] : items.map(\.url.path),
                                   session: session)
            }
            Divider()
            CommandMenuItems(ids: ["view.refresh"], session: session)
            Button(String(localized: "Manage Extensions…")) {
                SettingsTab.select(.extensions)
                openSettings()
            }
        } label: {
            Label(String(localized: "Actions"), systemImage: "ellipsis.circle")
        }
        .help(String(localized: "Actions for the selected items"))
    }
}
