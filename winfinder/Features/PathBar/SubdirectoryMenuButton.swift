import AppKit
import SwiftUI

/// The chevron between breadcrumbs. Clicking it lists the subfolders of `directory`
/// in a native menu. The folder is read only when the menu opens, so drawing the
/// path bar never touches the disk.
struct SubdirectoryMenuButton: NSViewRepresentable {
    let directory: URL
    let onSelect: (URL) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(parent: self) }

    func makeNSView(context: Context) -> NSButton {
        let image = NSImage(systemSymbolName: "chevron.right", accessibilityDescription: nil) ?? NSImage()
        let button = NSButton(image: image, target: context.coordinator, action: #selector(Coordinator.showMenu(_:)))
        button.isBordered = false
        button.imageScaling = .scaleNone
        button.symbolConfiguration = NSImage.SymbolConfiguration(textStyle: .caption1, scale: .small)
        button.contentTintColor = .tertiaryLabelColor
        button.setContentHuggingPriority(.required, for: .horizontal)
        return button
    }

    func updateNSView(_ button: NSButton, context: Context) {
        context.coordinator.parent = self
        let folder = FileManager.default.displayName(atPath: directory.path)
        button.setAccessibilityLabel(String(format: String(localized: "Folders in %@"), folder))
        button.toolTip = button.accessibilityLabel()
    }

    final class Coordinator: NSObject {
        var parent: SubdirectoryMenuButton

        init(parent: SubdirectoryMenuButton) { self.parent = parent }

        @objc func showMenu(_ sender: NSButton) {
            let menu = NSMenu()
            do {
                let directory = parent.directory
                let onSelect = parent.onSelect
                for name in try DirectoryLister.subdirectoryNames(of: directory) {
                    let url = directory.appendingPathComponent(name)
                    let icon = NSWorkspace.shared.icon(forFile: url.path)
                    icon.size = NSSize(width: 16, height: 16)
                    menu.addItem(NSMenuItem.action(name.replacingOccurrences(of: ":", with: "/"), image: icon) { onSelect(url) })
                }
                if menu.items.isEmpty {
                    menu.addItem(disabledItem(String(localized: "No Folders")))
                }
            } catch {
                menu.addItem(disabledItem(error.localizedDescription))
            }
            menu.popUp(positioning: nil, at: NSPoint(x: 0, y: sender.bounds.maxY + 4), in: sender)
        }

        private func disabledItem(_ title: String) -> NSMenuItem {
            let item = NSMenuItem(title: title, action: nil, keyEquivalent: "")
            item.isEnabled = false
            return item
        }
    }
}
