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

/// Builds the file list's right-click menu for the current targets.
enum FileContextMenu {
    static func populate(_ menu: NSMenu, for items: [FileItem], session: BrowserSession) {
        menu.removeAllItems()
        let model = session.model

        if let first = items.first {
            menu.addItem(NSMenuItem.action(String(localized: "Open"), symbol: "arrow.up.forward.app") { session.open(items) })
            if let openWith = openWithItem(for: first, model: model) { menu.addItem(openWith) }
            menu.addItem(NSMenuItem.action(String(localized: "AirDrop"), symbol: "dot.radiowaves.left.and.right") {
                session.airDrop(items)
            })
            menu.addItem(.separator())
            menu.addItem(NSMenuItem.action(String(localized: "Copy"), symbol: "doc.on.doc") { model.copy(items) })
            menu.addItem(NSMenuItem.action(String(localized: "Cut"), symbol: "scissors") { model.cut(items) })
        }

        let paste = NSMenuItem.action(String(localized: "Paste"), symbol: "doc.on.clipboard") { model.paste() }
        paste.isEnabled = model.canPaste()
        menu.addItem(paste)

        if !items.isEmpty {
            menu.addItem(.separator())
            if items.count == 1 {
                menu.addItem(NSMenuItem.action(String(localized: "Rename"), symbol: "pencil") {
                    model.selection = [items[0].url]
                    session.requestRename()
                })
            }
            let compress = NSMenuItem.action(String(localized: "Compress to ZIP"), symbol: "archivebox") { model.compress(items) }
            compress.isEnabled = !model.isCompressing
            menu.addItem(compress)
        }

        menu.addItem(.separator())
        menu.addItem(NSMenuItem.action(String(localized: "New Folder"), symbol: "folder.badge.plus") {
            session.requestNewItem(folder: true)
        })
        menu.addItem(NSMenuItem.action(String(localized: "New File"), symbol: "doc.badge.plus") {
            session.requestNewItem(folder: false)
        })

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
        // Items validate themselves; isEnabled above must be respected.
        menu.autoenablesItems = false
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
