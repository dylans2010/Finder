import SwiftUI

/// Menu-bar commands for the frontmost browser window. `@FocusedValue` resolves to
/// that window's session, so commands are disabled when no browser window is active
/// and can never act on a background window. The items themselves come from
/// `CommandRegistry`.
struct BrowserCommands: Commands {
    @FocusedValue(BrowserSession.self) private var session
    @AppStorage(PreferenceKey.showHiddenFiles) private var showHiddenFiles = false
    @AppStorage(PreferenceKey.folderToolsCalculateFolderSizes) private var calculatesFolderSizes = false

    var body: some Commands {
        CommandGroup(after: .newItem) {
            CommandMenuItems(ids: [
                "file.newTab", "file.reopenClosedTab", "file.closeOtherTabs", "file.closeTabsToRight",
                "file.renameTab", "file.moveTabToNewWindow", "",
                "file.newFolder", "file.newFile",
            ], session: session)
            templatesMenu
            CommandMenuItems(ids: [
                "", "file.open", "file.openInNewTab", "file.openInBackgroundTab", "file.openInNewWindow", "",
                "file.getInfo", "file.quickLook", "file.rename", "file.batchRename", "file.tags", "file.duplicate",
                "file.makeAlias", "file.makeSymlink", "",
                "file.compress", "file.extract", "file.trash",
            ], session: session)
        }

        CommandGroup(replacing: .undoRedo) {
            UndoRedoMenuItems(session: session)
        }

        CommandGroup(after: .pasteboard) {
            CommandMenuItems(ids: ["edit.copyPath"], session: session)
        }
        CommandGroup(after: .textEditing) {
            CommandMenuItems(ids: ["edit.find"], session: session)
        }

        CommandGroup(after: .toolbar) {
            CommandMenuItems(ids: ["view.asList", "view.asIcons", "view.asColumns", "view.asGallery", "", "view.inspector", "view.editPath", "view.refresh", ""], session: session)
            SplitViewMenuToggle(session: session)
            CommandMenuItems(ids: ["view.copyToOtherPane", "view.moveToOtherPane", "view.swapPanes", ""], session: session)
            Toggle(String(localized: "Show Hidden Files"), isOn: $showHiddenFiles)
                .keyboardShortcut(".", modifiers: [.command, .shift])
            Toggle(String(localized: "Calculate Folder Sizes"), isOn: $calculatesFolderSizes)
            Divider()
        }

        CommandMenu(String(localized: "Go")) {
            CommandMenuItems(ids: [
                "go.back", "go.forward", "go.up", "",
                "go.home", "go.desktop", "go.documents", "go.downloads", "go.applications", "go.utilities", "go.computer", "",
                "go.folder",
            ], session: session)
        }

        CommandMenu(String(localized: "Tools")) {
            CommandMenuItems(ids: ["tools.commandPalette", "", "tools.newSmartFolder", "", "tools.cleanFolder", "tools.organize", "tools.compare", "tools.exportListing", "", "tools.findInFolder", "tools.copyFolderStructure", "tools.createFolderStructure", "", "tools.customizeFolder", "tools.setFinderIcon", "tools.removeFinderIcon", "", "tools.terminal", "tools.openInEditor", "tools.favorite", "tools.templates"], session: session)
            CommandMenuItems(ids: ["", "tools.naturalLanguageSearch", "tools.suggestNames", "tools.describeFolder", "tools.intelligenceHistory"], session: session)
            CommandMenuItems(ids: ["", "tools.syncFolder", "tools.clearTransferQueue", "tools.operationHistory"], session: session)
        }
    }

    private var templatesMenu: some View {
        Menu(String(localized: "New File from Template")) {
            if let session {
                TemplateMenuItems(session: session)
            }
        }
        .disabled(session == nil)
    }
}

/// The built-in and user templates as menu items.
struct TemplateMenuItems: View {
    let session: BrowserSession

    var body: some View {
        ForEach(FileTemplateStore.builtIn) { template in
            Button(template.name) { session.createFile(from: template) }
        }
        if !session.templates.userTemplates.isEmpty {
            Divider()
            ForEach(session.templates.userTemplates) { template in
                Button(template.name) { session.createFile(from: template) }
            }
        }
        Divider()
        Button(String(localized: "Show Templates Folder")) { session.showTemplatesFolder() }
    }
}
