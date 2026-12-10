import SwiftUI

/// The editable path bar: breadcrumbs with subfolder menus, switching to a text
/// field for direct path entry when clicked or with Command-L.
struct PathBar: View {
    @Bindable var session: BrowserSession

    private var model: FileExplorerModel { session.model }

    var body: some View {
        Group {
            if session.isEditingPath {
                editor
            } else {
                breadcrumbs
            }
        }
        .frame(height: 28)
        .navigationControlBackground()
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
    }

    // MARK: Text entry

    private var editor: some View {
        PathTextField(initialText: model.currentPath, onSubmit: commit) {
            session.isEditingPath = false
        }
        .padding(.horizontal, 12)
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
        let name: String
        var id: URL { url }
    }

    private var crumbs: [Crumb] {
        var url = URL(fileURLWithPath: "/")
        var result = [Crumb(url: url, name: "/")]
        for component in model.currentPath.split(separator: "/") {
            url.appendPathComponent(String(component))
            result.append(Crumb(url: url, name: component.replacingOccurrences(of: ":", with: "/")))
        }
        return result
    }

    private var breadcrumbs: some View {
        let crumbs = crumbs
        return ScrollView(.horizontal) {
            HStack(spacing: 0) {
                ForEach(crumbs) { crumb in
                    let isCurrent = crumb.id == crumbs.last?.id
                    Button {
                        model.navigate(to: crumb.url.path)
                    } label: {
                        if crumb.url.path == "/" {
                            Label(FileManager.default.displayName(atPath: "/"), systemImage: "internaldrive")
                                .labelStyle(.iconOnly)
                        } else {
                            Text(crumb.name)
                        }
                    }
                    .buttonStyle(.accessoryBar)
                    .foregroundStyle(isCurrent ? .primary : .secondary)
                    .help(crumb.url.path)

                    SubdirectoryMenuButton(directory: crumb.url) { model.navigate(to: $0.path) }
                        .frame(width: 14, height: 22)
                }
            }
            .padding(.horizontal, 8)
        }
        .scrollIndicators(.hidden)
        .defaultScrollAnchor(.trailing)
        .contentShape(.capsule)
        .onTapGesture { session.isEditingPath = true }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(String(localized: "Path"))
        .accessibilityAction(named: Text("Edit Path")) { session.isEditingPath = true }
    }
}
