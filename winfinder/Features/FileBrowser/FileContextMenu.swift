import AppKit

/// Runs a closure when its menu item is chosen. The item retains it through
/// `representedObject`, because `target` is a weak reference.
private final class MenuActionTarget: NSObject {
    private let handler: () -> Void

    init(handler: @escaping () -> Void) { self.handler = handler }

    @objc func run() { handler() }
}

extension NSMenuItem {
    /// A menu item that runs a closure, so menus can be built declaratively.
    static func action(_ title: String, symbol: String? = nil, image: NSImage? = nil,
                       handler: @escaping () -> Void) -> NSMenuItem {
        let target = MenuActionTarget(handler: handler)
        let item = NSMenuItem(title: title, action: #selector(MenuActionTarget.run), keyEquivalent: "")
        item.target = target
        item.representedObject = target
        item.image = image ?? symbol.flatMap { NSImage(systemSymbolName: $0, accessibilityDescription: nil) }
        return item
    }
}

extension NSMenuItem {
    /// A menu item for a registered command, disabled when the command is.
    static func command(_ id: String, session: BrowserSession) -> NSMenuItem? {
        guard let command = CommandRegistry.command(id) else { return nil }
        let item = NSMenuItem.action(command.title, symbol: command.symbol) { CommandRegistry.run(command, in: session) }
        item.isEnabled = command.isEnabled(session)
        return item
    }

    static func submenu(_ title: String, symbol: String, items: [NSMenuItem]) -> NSMenuItem {
        let parent = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        parent.image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)
        let menu = NSMenu()
        menu.autoenablesItems = false
        items.forEach(menu.addItem)
        parent.submenu = menu
        return parent
    }
}

/// Builds the file list's right-click menu for the current selection, or for the
/// folder background when nothing is selected. Standard actions are the same
/// registered commands the menu bar and toolbar use.
enum FileContextMenu {
    static func populate(_ menu: NSMenu, session: BrowserSession) {
        menu.removeAllItems()
        // Items validate themselves; isEnabled must be respected.
        menu.autoenablesItems = false
        let model = session.model
        let items = session.selectedItems

        func add(_ ids: String...) {
            for id in ids {
                if id.isEmpty { menu.addItem(.separator()) }
                else if let item = NSMenuItem.command(id, session: session) { menu.addItem(item) }
            }
        }
        let paste = NSMenuItem.action(String(localized: "Paste"), symbol: "doc.on.clipboard") { model.paste() }
        paste.isEnabled = model.canPaste()
        let copyPath = NSMenuItem.submenu(String(localized: "Copy as Path"), symbol: "doc.on.clipboard", items: PathFormat.allCases.map { format in
            NSMenuItem.action(format.title) { session.copyPaths(format) }
        })

        if let first = items.first {
            let hasFolder = items.contains(where: \.isDirectory)
            add("file.open")
            if let openWith = openWithItem(for: first, model: model) { menu.addItem(openWith) }
            if session.preferredEditorURL != nil { add("tools.openInEditor") }
            if hasFolder { add("file.openInNewTab", "file.openInBackgroundTab", "file.openInNewWindow") }
            add("file.quickLook", "")
            menu.addItem(NSMenuItem.action(String(localized: "Copy"), symbol: "doc.on.doc") { model.copy(items) })
            menu.addItem(NSMenuItem.action(String(localized: "Cut"), symbol: "scissors") { model.cut(items) })
            menu.addItem(paste)
            add("file.duplicate")
            if session.splitView.isShown { add("view.copyToOtherPane", "view.moveToOtherPane") }
            menu.addItem(copyPath)
            add("", items.count > 1 ? "file.batchRename" : "file.rename", "file.tags", "file.compress")
            if items.count > 1 { add("tools.suggestNames") }
            if items.count == 1 { add("file.makeAlias", "file.makeSymlink") }
            if CommandRegistry.command("file.extract")?.isEnabled(session) == true { add("file.extract") }
            menu.addItem(.separator())
            let share = NSSharingServicePicker(items: items.map(\.url)).standardShareMenuItem
            share.image = NSImage(systemSymbolName: "square.and.arrow.up", accessibilityDescription: nil)
            menu.addItem(share)
            menu.addItem(NSMenuItem.action(String(localized: "AirDrop"), symbol: "dot.radiowaves.left.and.right") {
                session.airDrop(items)
            })
            add("file.getInfo")
            if hasFolder { add("", "tools.terminal", "tools.favorite") }
            if items.count == 1, first.isDirectory {
                add("", "tools.customizeFolder", "tools.setFinderIcon", "tools.removeFinderIcon", "tools.findInFolder", "tools.copyFolderStructure")
            }
        } else {
            add("file.newFolder", "file.newFile")
            menu.addItem(NSMenuItem.submenu(String(localized: "New File from Template"), symbol: "doc.badge.plus",
                                            items: templateItems(session: session)))
            menu.addItem(paste)
            menu.addItem(.separator())
            menu.addItem(NSMenuItem.action(String(localized: "Select All"), symbol: "checklist") {
                model.selection = Set(model.displayed.map(\.url))
            })
            add("view.refresh")
            menu.addItem(sortItem(model: model))
            let hidden = NSMenuItem.action(String(localized: "Show Hidden Files"), symbol: "eye.slash") {
                let defaults = UserDefaults.standard
                defaults.set(!defaults.bool(forKey: PreferenceKey.showHiddenFiles), forKey: PreferenceKey.showHiddenFiles)
            }
            hidden.state = model.showsHiddenFiles ? .on : .off
            menu.addItem(hidden)
            menu.addItem(.separator())
            menu.addItem(copyPath)
            add("file.getInfo", "tools.terminal", "tools.favorite", "", "tools.cleanFolder", "tools.organize", "tools.compare", "tools.exportListing")
            add("", "tools.customizeFolder", "tools.findInFolder", "tools.copyFolderStructure", "tools.createFolderStructure")
        }

        let actions = session.extensionActions(for: items)
        if !actions.isEmpty {
            let paths = items.isEmpty ? [model.currentPath] : items.map(\.url.path)
            menu.addItem(.separator())
            for action in actions {
                menu.addItem(extensionItem(name: action.name, icon: action.icon, content: action.content,
                                           paths: paths, session: session))
            }
        }

        if !items.isEmpty {
            menu.addItem(.separator())
            menu.addItem(NSMenuItem.action(String(localized: "Move to Trash"), symbol: "trash") {
                session.requestTrash(items, confirming: true)
            })
            // Hold Option to reveal the irreversible variant, as in Finder.
            let delete = NSMenuItem.action(String(localized: "Delete Permanently…"), symbol: "trash.slash") {
                session.requestPermanentDelete(items)
            }
            delete.isAlternate = true
            delete.keyEquivalentModifierMask = .option
            menu.addItem(delete)
        }
    }

    private static func templateItems(session: BrowserSession) -> [NSMenuItem] {
        var items = FileTemplateStore.builtIn.map { template in
            NSMenuItem.action(template.name) { session.createFile(from: template) }
        }
        let userTemplates = session.templates.userTemplates
        if !userTemplates.isEmpty {
            items.append(.separator())
            items += userTemplates.map { template in NSMenuItem.action(template.name) { session.createFile(from: template) } }
        }
        items.append(.separator())
        items.append(NSMenuItem.action(String(localized: "Show Templates Folder")) { session.showTemplatesFolder() })
        return items
    }

    private static func sortItem(model: FileExplorerModel) -> NSMenuItem {
        let keys: [(String, FileSort.Key)] = [
            (String(localized: "Name"), .name), (String(localized: "Date Modified"), .dateModified), (String(localized: "Size"), .size),
        ]
        var items = keys.map { title, key in
            let item = NSMenuItem.action(title) { model.sort.key = key }
            item.state = model.sort.key == key ? .on : .off
            return item
        }
        items.append(.separator())
        for (title, ascending) in [(String(localized: "Ascending"), true), (String(localized: "Descending"), false)] {
            let item = NSMenuItem.action(title) { model.sort.ascending = ascending }
            item.state = model.sort.ascending == ascending ? .on : .off
            items.append(item)
        }
        return NSMenuItem.submenu(String(localized: "Sort By"), symbol: "arrow.up.arrow.down", items: items)
    }

    private static func openWithItem(for item: FileItem, model: FileExplorerModel) -> NSMenuItem? {
        let applications = NSWorkspace.shared.urlsForApplications(toOpen: item.url).prefix(15)
        guard !applications.isEmpty else { return nil }
        let parent = NSMenuItem(title: String(localized: "Open With…"), action: nil, keyEquivalent: "")
        parent.image = NSImage(systemSymbolName: "square.and.arrow.up.on.square", accessibilityDescription: nil)
        let submenu = NSMenu()
        for application in applications {
            let icon = NSWorkspace.shared.icon(forFile: application.path)
            icon.size = NSSize(width: 16, height: 16)
            let name = FileManager.default.displayName(atPath: application.path)
            submenu.addItem(NSMenuItem.action(name, image: icon) { model.open(item, with: application) })
        }
        parent.submenu = submenu
        return parent
    }

    private static func extensionItem(name: String, icon: NSImage?, content: WFActionContent,
                                      paths: [String], session: BrowserSession) -> NSMenuItem {
        switch content {
        case .command(let command):
            return NSMenuItem.action(name, image: icon) { session.run(command, named: name, on: paths) }
        case .submenu(let children):
            let parent = NSMenuItem(title: name, action: nil, keyEquivalent: "")
            parent.image = icon
            let submenu = NSMenu()
            for child in children {
                switch child {
                case .separator:
                    submenu.addItem(.separator())
                case .action(let childName, let childIcon, let childContent):
                    submenu.addItem(extensionItem(name: childName, icon: childIcon, content: childContent,
                                                  paths: paths, session: session))
                }
            }
            parent.submenu = submenu
            return parent
        }
    }
}
