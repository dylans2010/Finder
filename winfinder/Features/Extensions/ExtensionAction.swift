import AppKit

enum WFActionContext: String, CaseIterable {
    case file, folder, background
}

/// A loaded, runnable extension as shown in menus.
struct WFAction: Identifiable {
    let id: URL
    let name: String
    let icon: NSImage?
    let extensions: [String]
    let contexts: Set<WFActionContext>
    let content: WFActionContent

    func matches(ext: String, context: WFActionContext) -> Bool {
        contexts.contains(context) && (extensions.contains("*") || extensions.contains(ext.lowercased()))
    }

    func matchesContext(_ context: WFActionContext) -> Bool {
        contexts.contains(context)
    }
}

indirect enum WFActionContent {
    case command(String)
    case submenu([WFMenuItem])
}

enum WFMenuItem {
    case action(name: String, icon: NSImage?, content: WFActionContent)
    case separator
}

extension WFAction {
    private static let iconSize = NSSize(width: 16, height: 16)

    /// Builds the menu model. Returns nil when the manifest declares neither a
    /// command nor a submenu.
    init?(manifest: ExtensionManifest, id: URL, siblingIconURL: URL?) {
        let content: WFActionContent
        if let command = manifest.command {
            content = .command(command)
        } else if let submenu = manifest.submenu {
            content = .submenu(Self.menuItems(from: submenu))
        } else {
            return nil
        }
        self.id = id
        name = manifest.name
        icon = Self.menuIcon(atPath: manifest.icon) ?? Self.menuIcon(atPath: siblingIconURL?.path)
        extensions = manifest.extensions.map { $0.lowercased() }
        contexts = manifest.context.map { Set($0.compactMap(WFActionContext.init(rawValue:))) } ?? [.file, .folder]
        self.content = content
    }

    private static func menuItems(from items: [ExtensionManifest.Item]) -> [WFMenuItem] {
        items.compactMap { item in
            if item.separator == true { return .separator }
            guard let name = item.name else { return nil }
            let icon = menuIcon(atPath: item.icon)
            if let command = item.command {
                return .action(name: name, icon: icon, content: .command(command))
            }
            if let submenu = item.submenu {
                return .action(name: name, icon: icon, content: .submenu(menuItems(from: submenu)))
            }
            return nil
        }
    }

    private static func menuIcon(atPath path: String?) -> NSImage? {
        guard let path, let image = NSImage(contentsOfFile: path),
              image.size.width > 0, image.size.height > 0 else { return nil }
        image.size = iconSize
        return image
    }
}
