import SwiftUI

/// Extension actions rendered as SwiftUI menu content (used by the toolbar's
/// Actions menu; the right-click menu builds the AppKit equivalent).
struct ExtensionMenuItems: View {
    let actions: [WFAction]
    let paths: [String]
    let session: BrowserSession

    var body: some View {
        ForEach(actions) { action in
            ExtensionMenuEntry(name: action.name, icon: action.icon, content: action.content,
                               paths: paths, session: session)
        }
    }
}

private struct ExtensionMenuEntry: View {
    let name: String
    let icon: NSImage?
    let content: WFActionContent
    let paths: [String]
    let session: BrowserSession

    var body: some View {
        switch content {
        case .command(let command):
            Button { session.run(command, named: name, on: paths) } label: { label }
        case .submenu(let children):
            Menu {
                ForEach(Array(children.enumerated()), id: \.offset) { _, child in
                    switch child {
                    case .separator:
                        Divider()
                    case .action(let childName, let childIcon, let childContent):
                        ExtensionMenuEntry(name: childName, icon: childIcon, content: childContent,
                                           paths: paths, session: session)
                    }
                }
            } label: { label }
        }
    }

    @ViewBuilder
    private var label: some View {
        if let icon {
            Label { Text(name) } icon: { Image(nsImage: icon) }
        } else {
            Text(name)
        }
    }
}
