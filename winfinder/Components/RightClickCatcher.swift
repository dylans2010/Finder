import AppKit
import SwiftUI

/// Shows an AppKit context menu over a SwiftUI view. It is invisible to every
/// event except a secondary click, so clicks, drags and scrolling pass through.
/// `prepare` runs first (to select the clicked item), then `populate` fills the menu.
struct RightClickCatcher: NSViewRepresentable {
    let prepare: () -> Void
    let populate: (NSMenu) -> Void

    func makeNSView(context: Context) -> CatcherView { CatcherView() }

    func updateNSView(_ view: CatcherView, context: Context) {
        view.prepare = prepare
        view.populate = populate
    }

    final class CatcherView: NSView {
        var prepare: () -> Void = {}
        var populate: (NSMenu) -> Void = { _ in }

        override func hitTest(_ point: NSPoint) -> NSView? {
            guard let event = NSApp.currentEvent else { return nil }
            let isSecondaryClick = event.type == .rightMouseDown
                || (event.type == .leftMouseDown && event.modifierFlags.contains(.control))
            return isSecondaryClick ? super.hitTest(point) : nil
        }

        override func rightMouseDown(with event: NSEvent) { showMenu(for: event) }

        override func mouseDown(with event: NSEvent) {
            if event.modifierFlags.contains(.control) { showMenu(for: event) } else { super.mouseDown(with: event) }
        }

        private func showMenu(for event: NSEvent) {
            prepare()
            let menu = NSMenu()
            populate(menu)
            NSMenu.popUpContextMenu(menu, with: event, for: self)
        }
    }
}
