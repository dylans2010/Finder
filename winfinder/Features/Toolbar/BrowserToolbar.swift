import SwiftUI

/// The window toolbar. Buttons run commands from `CommandRegistry`.
///
/// It is deliberately not a customizable (`toolbar(id:)`) toolbar: with one,
/// AppKit throws while inserting items as soon as a second browser window or tab
/// opens, because every window's toolbar shares one configuration.
struct BrowserToolbar: ToolbarContent {
    let session: BrowserSession
    @Environment(\.openSettings) private var openSettings

    private var model: FileExplorerModel { session.model }

    var body: some ToolbarContent {
        ToolbarItem(placement: .navigation) { commandButton("go.back") }
        ToolbarItem(placement: .navigation) { commandButton("go.forward") }
        ToolbarItem(placement: .navigation) { commandButton("go.up") }
        ToolbarItem {
            @Bindable var session = session
            Picker(String(localized: "View"), selection: $session.viewMode) {
                ForEach(BrowserViewMode.allCases) { mode in
                    Label(mode.title, systemImage: mode.symbol).tag(mode)
                }
            }
            .pickerStyle(.segmented)
            .help(String(localized: "Show items as a list or as icons"))
        }
        ToolbarItem { newMenu }
        ToolbarItem { sortMenu }
        ToolbarItem { actionsMenu }
        ToolbarItem { commandButton("view.inspector") }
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
                Text("Kind").tag(FileSort.Key.kind)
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
