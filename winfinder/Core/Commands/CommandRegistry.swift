import SwiftUI

/// One user-invocable action. Menus, the toolbar and the command palette all
/// render and run commands from `CommandRegistry`, so an action has a single
/// implementation and a single enabled-state rule.
struct AppCommand: Identifiable {
    enum Category: String, CaseIterable {
        case file, edit, view, go, tools

        var title: String {
            switch self {
            case .file: String(localized: "File")
            case .edit: String(localized: "Edit")
            case .view: String(localized: "View")
            case .go: String(localized: "Go")
            case .tools: String(localized: "Tools")
            }
        }
    }

    let id: String
    let title: String
    let symbol: String
    let category: Category
    var shortcut: KeyboardShortcut?
    var isEnabled: (BrowserSession) -> Bool = { _ in true }
    let action: (BrowserSession) -> Void

    /// e.g. "⇧⌘G", for the palette and the shortcuts window.
    var shortcutDescription: String? {
        guard let shortcut else { return nil }
        var text = ""
        if shortcut.modifiers.contains(.control) { text += "⌃" }
        if shortcut.modifiers.contains(.option) { text += "⌥" }
        if shortcut.modifiers.contains(.shift) { text += "⇧" }
        if shortcut.modifiers.contains(.command) { text += "⌘" }
        switch shortcut.key {
        case .upArrow: text += "↑"
        case .downArrow: text += "↓"
        case .leftArrow: text += "←"
        case .rightArrow: text += "→"
        case .delete: text += "⌫"
        case .return: text += "↩"
        case .space: text += "Space"
        case CommandRegistry.f2Key: text += "F2"
        default: text += String(shortcut.key.character).uppercased()
        }
        return text
    }
}

enum CommandRegistry {
    static let f2Key: KeyEquivalent = {
        guard let scalar = UnicodeScalar(NSF2FunctionKey) else { return KeyEquivalent("\u{F705}") }
        return KeyEquivalent(Character(scalar))
    }()

    static let all: [AppCommand] = file + edit + view + go + tools
    private static let byID = Dictionary(all.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })

    static func command(_ id: String) -> AppCommand? { byID[id] }

    /// Runs a command if it is currently enabled, and remembers it for the palette.
    static func run(_ command: AppCommand, in session: BrowserSession, defaults: UserDefaults = .standard) {
        guard command.isEnabled(session) else { return }
        var recent = defaults.stringArray(forKey: PreferenceKey.recentCommands) ?? []
        recent.removeAll { $0 == command.id }
        recent.insert(command.id, at: 0)
        defaults.set(Array(recent.prefix(8)), forKey: PreferenceKey.recentCommands)
        command.action(session)
    }

    static var recentIDs: [String] {
        UserDefaults.standard.stringArray(forKey: PreferenceKey.recentCommands) ?? []
    }

    // MARK: Definitions

    private static let hasSelection: (BrowserSession) -> Bool = { !$0.model.selection.isEmpty }
    private static let hasSingleSelection: (BrowserSession) -> Bool = { $0.model.selection.count == 1 }

    private static let file: [AppCommand] = [
        AppCommand(id: "file.newTab", title: String(localized: "New Tab"), symbol: "plus.rectangle.on.rectangle", category: .file,
                   shortcut: KeyboardShortcut("t")) { $0.openNewTab() },
        AppCommand(id: "file.reopenClosedTab", title: String(localized: "Reopen Closed Tab"), symbol: "arrow.uturn.backward", category: .file,
                   shortcut: KeyboardShortcut("t", modifiers: [.command, .shift]),
                   isEnabled: { $0.canReopenClosedTab }) { $0.reopenClosedTab() },
        AppCommand(id: "file.closeOtherTabs", title: String(localized: "Close Other Tabs"), symbol: "xmark.rectangle", category: .file,
                   isEnabled: { $0.hasOtherTabs }) { $0.closeOtherTabs() },
        AppCommand(id: "file.closeTabsToRight", title: String(localized: "Close Tabs to the Right"), symbol: "xmark.rectangle", category: .file,
                   isEnabled: { $0.hasTabsToTheRight }) { $0.closeTabsToTheRight() },
        AppCommand(id: "file.renameTab", title: String(localized: "Rename Tab…"), symbol: "character.cursor.ibeam", category: .file) {
            $0.isShowingRenameTab = true
        },
        AppCommand(id: "file.moveTabToNewWindow", title: String(localized: "Move Tab to New Window"), symbol: "macwindow.on.rectangle", category: .file,
                   isEnabled: { $0.hasOtherTabs }) { $0.moveTabToNewWindow() },
        AppCommand(id: "file.newFolder", title: String(localized: "New Folder"), symbol: "folder.badge.plus", category: .file,
                   shortcut: KeyboardShortcut("n", modifiers: [.command, .shift])) { $0.requestNewItem(folder: true) },
        AppCommand(id: "file.newFile", title: String(localized: "New File"), symbol: "doc.badge.plus", category: .file,
                   shortcut: KeyboardShortcut("f", modifiers: [.command, .shift])) { $0.requestNewItem(folder: false) },
        AppCommand(id: "file.open", title: String(localized: "Open"), symbol: "arrow.up.forward.app", category: .file,
                   shortcut: KeyboardShortcut("o"), isEnabled: hasSelection) { $0.open($0.selectedItems) },
        AppCommand(id: "file.openInNewTab", title: String(localized: "Open in New Tab"), symbol: "plus.rectangle.on.rectangle", category: .file,
                   isEnabled: { $0.selectedItems.contains(where: \.isDirectory) }) { session in
                       session.selectedItems.filter(\.isDirectory).forEach { session.openInPreferredTab(at: $0.url.path) }
                   },
        AppCommand(id: "file.openInBackgroundTab", title: String(localized: "Open in Background Tab"), symbol: "rectangle.stack.badge.plus", category: .file,
                   isEnabled: { $0.selectedItems.contains(where: \.isDirectory) }) { session in
                       session.selectedItems.filter(\.isDirectory).forEach { session.openBackgroundTab(at: $0.url.path) }
                   },
        AppCommand(id: "file.openInNewWindow", title: String(localized: "Open in New Window"), symbol: "macwindow.badge.plus", category: .file,
                   isEnabled: { $0.selectedItems.contains(where: \.isDirectory) }) { session in
                       session.selectedItems.filter(\.isDirectory).forEach { session.openNewWindow(at: $0.url.path) }
                   },
        AppCommand(id: "file.duplicate", title: String(localized: "Duplicate"), symbol: "plus.square.on.square", category: .file,
                   shortcut: KeyboardShortcut("d"),
                   isEnabled: { !$0.model.selection.isEmpty }) { $0.model.duplicate($0.selectedItems) },
        AppCommand(id: "file.rename", title: String(localized: "Rename"), symbol: "pencil", category: .file,
                   shortcut: KeyboardShortcut(f2Key, modifiers: []), isEnabled: hasSingleSelection) { $0.requestRename() },
        AppCommand(id: "file.batchRename", title: String(localized: "Rename Items…"), symbol: "pencil.line", category: .file,
                   isEnabled: { $0.model.selection.count > 1 }) { $0.isShowingBatchRename = true },
        AppCommand(id: "file.tags", title: String(localized: "Tags…"), symbol: "tag", category: .file,
                   isEnabled: hasSelection) { $0.isShowingTags = true },
        AppCommand(id: "file.makeAlias", title: String(localized: "Make Alias"), symbol: "arrowshape.turn.up.right", category: .file,
                   isEnabled: hasSingleSelection) { $0.model.createAlias(to: $0.selectedItems[0]) },
        AppCommand(id: "file.makeSymlink", title: String(localized: "Make Symbolic Link"), symbol: "link", category: .file,
                   isEnabled: hasSingleSelection) { $0.model.createSymbolicLink(to: $0.selectedItems[0]) },
        AppCommand(id: "file.getInfo", title: String(localized: "Get Info"), symbol: "info.circle", category: .file,
                   shortcut: KeyboardShortcut("i")) { $0.showInfo() },
        AppCommand(id: "file.quickLook", title: String(localized: "Quick Look"), symbol: "eye", category: .file,
                   shortcut: KeyboardShortcut("y"), isEnabled: hasSelection) { $0.toggleQuickLook() },
        AppCommand(id: "file.compress", title: String(localized: "Compress to ZIP"), symbol: "archivebox", category: .file,
                   isEnabled: { !$0.model.selection.isEmpty && !$0.model.isCompressing }) { $0.model.compress($0.selectedItems) },
        AppCommand(id: "file.extract", title: String(localized: "Extract Archive"), symbol: "shippingbox", category: .file,
                   isEnabled: { $0.selectedItems.count == 1 && $0.selectedItems[0].url.pathExtension.lowercased() == "zip" }) {
                       $0.model.extract($0.selectedItems[0])
                   },
        AppCommand(id: "file.trash", title: String(localized: "Move to Trash"), symbol: "trash", category: .file,
                   shortcut: KeyboardShortcut(.delete), isEnabled: hasSelection) { $0.requestTrash($0.selectedItems, confirming: $0.confirmsTrash) },
    ]

    private static let edit: [AppCommand] = [
        // ⌘Z and ⇧⌘Z belong to the Edit menu (UndoRedoMenuItems), which also serves text fields.
        AppCommand(id: "edit.undo", title: String(localized: "Undo"), symbol: "arrow.uturn.backward", category: .edit,
                   isEnabled: { $0.canUndoFileOperation }) { $0.undoFileOperation() },
        AppCommand(id: "edit.redo", title: String(localized: "Redo"), symbol: "arrow.uturn.forward", category: .edit,
                   isEnabled: { $0.canRedoFileOperation }) { $0.redoFileOperation() },
        AppCommand(id: "edit.copyPath", title: String(localized: "Copy as Path"), symbol: "doc.on.clipboard", category: .edit,
                   shortcut: KeyboardShortcut("c", modifiers: [.command, .option])) { $0.copyPaths(.posix) },
        AppCommand(id: "edit.find", title: String(localized: "Find"), symbol: "magnifyingglass", category: .edit,
                   shortcut: KeyboardShortcut("f")) { $0.focusSearch() },
    ]

    private static let view: [AppCommand] = [
        AppCommand(id: "view.asList", title: BrowserViewMode.list.title, symbol: BrowserViewMode.list.symbol, category: .view,
                   shortcut: KeyboardShortcut("1")) { $0.viewMode = .list },
        AppCommand(id: "view.asIcons", title: BrowserViewMode.icons.title, symbol: BrowserViewMode.icons.symbol, category: .view,
                   shortcut: KeyboardShortcut("2")) { $0.viewMode = .icons },
        AppCommand(id: "view.asColumns", title: BrowserViewMode.columns.title, symbol: BrowserViewMode.columns.symbol, category: .view,
                   shortcut: KeyboardShortcut("3")) { $0.viewMode = .columns },
        AppCommand(id: "view.asGallery", title: BrowserViewMode.gallery.title, symbol: BrowserViewMode.gallery.symbol, category: .view,
                   shortcut: KeyboardShortcut("4")) { $0.viewMode = .gallery },
        AppCommand(id: "view.splitView", title: String(localized: "Show Split View"), symbol: "rectangle.split.2x1", category: .view,
                   shortcut: KeyboardShortcut("s", modifiers: [.command, .option])) { $0.splitView.isShown.toggle() },
        AppCommand(id: "view.copyToOtherPane", title: String(localized: "Copy to Other Pane"), symbol: "doc.on.doc", category: .view,
                   isEnabled: { $0.splitView.canTransfer(from: $0, copy: true) }) { $0.splitView.transfer(from: $0, copy: true) },
        AppCommand(id: "view.moveToOtherPane", title: String(localized: "Move to Other Pane"), symbol: "arrowshape.turn.up.right", category: .view,
                   isEnabled: { $0.splitView.canTransfer(from: $0, copy: false) }) { $0.splitView.transfer(from: $0, copy: false) },
        AppCommand(id: "view.swapPanes", title: String(localized: "Swap Panes"), symbol: "arrow.left.arrow.right", category: .view,
                   isEnabled: { $0.splitView.canSwap }) { $0.splitView.swap() },
        AppCommand(id: "view.inspector", title: String(localized: "Inspector"), symbol: "sidebar.trailing", category: .view,
                   shortcut: KeyboardShortcut("i", modifiers: [.command, .option])) { $0.isInspectorPresented.toggle() },
        AppCommand(id: "view.editPath", title: String(localized: "Edit Path"), symbol: "character.cursor.ibeam", category: .view,
                   shortcut: KeyboardShortcut("l")) { $0.isEditingPath = true },
        AppCommand(id: "view.refresh", title: String(localized: "Refresh"), symbol: "arrow.clockwise", category: .view,
                   shortcut: KeyboardShortcut("r")) { $0.model.reload() },
        AppCommand(id: "view.calculateFolderSizes", title: String(localized: "Calculate Folder Sizes"), symbol: "scalemass", category: .view) { _ in
            let defaults = UserDefaults.standard
            defaults.set(!defaults.bool(forKey: PreferenceKey.folderToolsCalculateFolderSizes), forKey: PreferenceKey.folderToolsCalculateFolderSizes)
        },
    ]

    private static let go: [AppCommand] = [
        AppCommand(id: "go.back", title: String(localized: "Back"), symbol: "chevron.left", category: .go,
                   shortcut: KeyboardShortcut("["), isEnabled: { $0.model.canGoBack }) { $0.model.navigateBack() },
        AppCommand(id: "go.forward", title: String(localized: "Forward"), symbol: "chevron.right", category: .go,
                   shortcut: KeyboardShortcut("]"), isEnabled: { $0.model.canGoForward }) { $0.model.navigateForward() },
        AppCommand(id: "go.up", title: String(localized: "Enclosing Folder"), symbol: "arrow.up", category: .go,
                   shortcut: KeyboardShortcut(.upArrow), isEnabled: { $0.model.canGoUp }) { $0.model.navigateUp() },
        AppCommand(id: "go.folder", title: String(localized: "Go to Folder…"), symbol: "arrow.right.to.line", category: .go,
                   shortcut: KeyboardShortcut("g", modifiers: [.command, .shift])) { $0.isShowingGoToFolder = true },
        AppCommand(id: "go.home", title: String(localized: "Home"), symbol: "house", category: .go,
                   shortcut: KeyboardShortcut("h", modifiers: [.command, .shift])) {
                       $0.model.navigate(to: FileManager.default.homeDirectoryForCurrentUser.path)
                   },
        AppCommand(id: "go.desktop", title: String(localized: "Desktop"), symbol: "menubar.dock.rectangle", category: .go,
                   shortcut: KeyboardShortcut("d", modifiers: [.command, .shift])) { $0.navigate(to: .desktopDirectory) },
        AppCommand(id: "go.documents", title: String(localized: "Documents"), symbol: "doc", category: .go,
                   shortcut: KeyboardShortcut("o", modifiers: [.command, .shift])) { $0.navigate(to: .documentDirectory) },
        AppCommand(id: "go.downloads", title: String(localized: "Downloads"), symbol: "arrow.down.circle", category: .go,
                   shortcut: KeyboardShortcut("l", modifiers: [.command, .option])) { $0.navigate(to: .downloadsDirectory) },
        AppCommand(id: "go.applications", title: String(localized: "Applications"), symbol: "app.dashed", category: .go,
                   shortcut: KeyboardShortcut("a", modifiers: [.command, .shift])) {
                       $0.navigate(to: .applicationDirectory, domain: .localDomainMask)
                   },
        AppCommand(id: "go.utilities", title: String(localized: "Utilities"), symbol: "wrench.and.screwdriver", category: .go,
                   shortcut: KeyboardShortcut("u", modifiers: [.command, .shift])) { $0.model.navigate(to: "/System/Applications/Utilities") },
        AppCommand(id: "go.computer", title: String(localized: "Computer"), symbol: "desktopcomputer", category: .go,
                   shortcut: KeyboardShortcut("c", modifiers: [.command, .shift])) { $0.model.navigate(to: "/") },
    ]

    private static let tools: [AppCommand] = [
        AppCommand(id: "tools.commandPalette", title: String(localized: "Command Palette…"), symbol: "command", category: .tools,
                   shortcut: KeyboardShortcut("p", modifiers: [.command, .shift])) { $0.isShowingCommandPalette = true },
        AppCommand(id: "tools.terminal", title: String(localized: "Open in Terminal"), symbol: "terminal", category: .tools) { $0.openInTerminal() },
        AppCommand(id: "tools.openInEditor", title: String(localized: "Open in Editor"), symbol: "chevron.left.forwardslash.chevron.right", category: .tools,
                   isEnabled: { !$0.model.selection.isEmpty && $0.preferredEditorURL != nil }) { $0.openInEditor() },
        AppCommand(id: "tools.cleanFolder", title: String(localized: "Clean Folder…"), symbol: "sparkles", category: .tools) {
            $0.isShowingCleanup = true
        },
        AppCommand(id: "tools.newSmartFolder", title: String(localized: "New Smart Folder…"), symbol: "gearshape.2", category: .tools) {
            $0.newSmartFolder()
        },
        AppCommand(id: "tools.organize", title: String(localized: "Organize Folder…"), symbol: "tray.2", category: .tools,
                   isEnabled: { $0.model.items.contains { !$0.isDirectory } && !$0.model.isShowingSearchResults }) {
                       $0.isShowingOrganize = true
                   },
        AppCommand(id: "tools.compare", title: String(localized: "Compare with Folder…"), symbol: "arrow.left.arrow.right", category: .tools) {
            $0.isShowingCompare = true
        },
        AppCommand(id: "tools.exportListing", title: String(localized: "Export Directory Listing…"), symbol: "list.bullet.rectangle", category: .tools,
                   isEnabled: { !$0.model.displayed.isEmpty }) { $0.exportListing() },
        AppCommand(id: "tools.favorite", title: String(localized: "Add or Remove Favorite"), symbol: "star", category: .tools,
                   isEnabled: { $0.selectedItems.isEmpty || $0.selectedItems.contains(where: \.isDirectory) }) { session in
                       let folders = session.selectedItems.filter(\.isDirectory).map(\.url.path)
                       for path in folders.isEmpty ? [session.model.currentPath] : folders { session.toggleFavorite(path) }
                   },
        AppCommand(id: "tools.templates", title: String(localized: "Show Templates Folder"), symbol: "doc.on.doc", category: .tools) {
            $0.showTemplatesFolder()
        },
        AppCommand(id: "tools.naturalLanguageSearch", title: String(localized: "Find with Natural Language…"), symbol: "text.magnifyingglass",
                   category: .tools) { $0.intelligenceSheet = .naturalLanguageSearch },
        AppCommand(id: "tools.suggestNames", title: String(localized: "Suggest Names…"), symbol: "wand.and.stars", category: .tools,
                   isEnabled: { BatchNameSuggestions.selectionLimit.contains($0.selectedItems.count) && !$0.selectedItems.contains(where: \.isDirectory) }) {
                       $0.intelligenceSheet = .suggestNames
                   },
        AppCommand(id: "tools.describeFolder", title: String(localized: "Describe Folder…"), symbol: "doc.text.magnifyingglass",
                   category: .tools) { $0.intelligenceSheet = .describeFolder },
        AppCommand(id: "tools.intelligenceHistory", title: String(localized: "Intelligence History…"), symbol: "clock.arrow.circlepath",
                   category: .tools) { $0.intelligenceSheet = .history },
        AppCommand(id: "tools.customizeFolder", title: String(localized: "Customize Folder…"), symbol: "paintbrush", category: .tools,
                   isEnabled: { $0.folderToolsTarget != nil }) { $0.showFolderTool(FolderToolsSheet.customize) },
        AppCommand(id: "tools.setFinderIcon", title: String(localized: "Set Finder Icon…"), symbol: "photo.badge.plus", category: .tools,
                   isEnabled: { $0.folderToolsTarget != nil }) { $0.chooseFinderIcon() },
        AppCommand(id: "tools.removeFinderIcon", title: String(localized: "Remove Finder Icon"), symbol: "photo.badge.minus", category: .tools,
                   isEnabled: { $0.folderToolsTarget != nil }) { $0.removeFinderIcon() },
        AppCommand(id: "tools.findInFolder", title: String(localized: "Find in Folder…"), symbol: "doc.text.magnifyingglass", category: .tools,
                   isEnabled: { $0.folderToolsTarget != nil }) { $0.showFolderTool(FolderToolsSheet.find) },
        AppCommand(id: "tools.copyFolderStructure", title: String(localized: "Copy Folder Structure…"), symbol: "square.on.square.dashed", category: .tools,
                   isEnabled: { $0.folderToolsTarget != nil }) { $0.showFolderTool(FolderToolsSheet.copyStructure) },
        AppCommand(id: "tools.createFolderStructure", title: String(localized: "Create Folder Structure…"), symbol: "list.bullet.indent", category: .tools,
                   isEnabled: { $0.folderToolsTarget != nil }) { $0.showFolderTool(FolderToolsSheet.createStructure) },
        AppCommand(id: "tools.syncFolder", title: String(localized: "Sync Folder…"), symbol: "arrow.triangle.2.circlepath", category: .tools,
                   isEnabled: { $0.model.smartFolder == nil }) { $0.isShowingSyncFolder = true },
        AppCommand(id: "tools.operationHistory", title: String(localized: "File Operation History…"), symbol: "clock.arrow.circlepath",
                   category: .tools) { $0.openOperationHistory?() },
        AppCommand(id: "tools.clearTransferQueue", title: String(localized: "Clear Transfer Queue"), symbol: "xmark.circle", category: .tools,
                   isEnabled: { $0.model.queuedTransferCount > 0 }) { $0.model.clearTransferQueue() },
    ]
}

/// Menu items for a list of command identifiers; an empty identifier is a divider.
struct CommandMenuItems: View {
    let ids: [String]
    let session: BrowserSession?

    var body: some View {
        ForEach(Array(ids.enumerated()), id: \.offset) { _, id in
            if id.isEmpty {
                Divider()
            } else if let command = CommandRegistry.command(id) {
                Button(command.title) {
                    if let session { CommandRegistry.run(command, in: session) }
                }
                .keyboardShortcut(command.shortcut)
                .disabled(session.map { !command.isEnabled($0) } ?? true)
            }
        }
    }
}
