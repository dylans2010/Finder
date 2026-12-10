import SwiftUI

/// The editable path bar: a compact row of breadcrumbs with subfolder menus,
/// switching to a text field for direct path entry when its empty area is clicked
/// or with Command-L.
struct PathBar: View {
    let session: BrowserSession

    private var model: FileExplorerModel { session.model }

    var body: some View {
        Group {
            if session.isEditingPath {
                PathTextField(initialText: model.currentPath, onSubmit: commit) {
                    session.isEditingPath = false
                }
                .padding(.horizontal, 10)
            } else {
                breadcrumbs
            }
        }
        .font(.callout)
        .frame(height: 24)
    }

    /// Navigates to the typed path. A file path opens its folder and selects the
    /// file. An invalid path is refused so it can be corrected.
    private func commit(_ text: String) -> Bool {
        let typed = text.trimmingCharacters(in: .whitespaces)
        let url = URL(fileURLWithPath: (typed as NSString).expandingTildeInPath).standardizedFileURL
        if model.navigate(to: url.path) {
            session.isEditingPath = false
            return true
        }
        if FileManager.default.fileExists(atPath: url.path),
           model.navigate(to: url.deletingLastPathComponent().path) {
            model.pendingSelectURL = url
            model.reload()
            session.isEditingPath = false
            return true
        }
        return false
    }

    // MARK: Breadcrumbs

    private struct Crumb: Identifiable {
        let url: URL
        var id: URL { url }
        var name: String { FileManager.default.displayName(atPath: url.path) }
        var icon: NSImage {
            let icon = NSWorkspace.shared.icon(forFile: url.path)
            icon.size = NSSize(width: 14, height: 14)
            return icon
        }
    }

    private var crumbs: [Crumb] {
        var url = URL(fileURLWithPath: "/")
        var result = [Crumb(url: url)]
        for component in model.currentPath.split(separator: "/") {
            url.appendPathComponent(String(component))
            result.append(Crumb(url: url))
        }
        return result
    }

    private var breadcrumbs: some View {
        let crumbs = crumbs
        return ScrollViewReader { proxy in
            ScrollView(.horizontal) {
                HStack(spacing: 2) {
                    ForEach(crumbs) { crumb in
                        Button {
                            model.navigate(to: crumb.url.path)
                        } label: {
                            Label {
                                Text(crumb.name).lineLimit(1)
                            } icon: {
                                Image(nsImage: crumb.icon)
                            }
                        }
                        .buttonStyle(.borderless)
                        .foregroundStyle(crumb.id == crumbs.last?.id ? .primary : .secondary)
                        .help(crumb.url.path)

                        SubdirectoryMenuButton(directory: crumb.url) { model.navigate(to: $0.path) }
                            .frame(width: 12, height: 20)
                            .id(crumb.id)
                    }
                }
                .padding(.horizontal, 10)
            }
            .scrollIndicators(.hidden)
            // A long path keeps its deepest folders in view; a short one stays left-aligned.
            .onChange(of: model.currentPath, initial: true) {
                if let last = crumbs.last { proxy.scrollTo(last.id, anchor: .trailing) }
            }
        }
        .contentShape(.rect)
        .onTapGesture { session.isEditingPath = true }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(String(localized: "Path"))
        .accessibilityAction(named: Text("Edit Path")) { session.isEditingPath = true }
    }
}
