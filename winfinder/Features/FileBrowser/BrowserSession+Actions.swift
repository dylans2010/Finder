import AppKit
import Quartz
import UniformTypeIdentifiers

/// How "Copy as Path" renders the selected items.
enum PathFormat: CaseIterable {
    case posix, fileURL, shellEscaped, relative, name, nameWithoutExtension, parent

    var title: String {
        switch self {
        case .posix: String(localized: "POSIX Path")
        case .fileURL: String(localized: "File URL")
        case .shellEscaped: String(localized: "Shell-Escaped Path")
        case .relative: String(localized: "Path Relative to Current Folder")
        case .name: String(localized: "Name")
        case .nameWithoutExtension: String(localized: "Name Without Extension")
        case .parent: String(localized: "Enclosing Folder Path")
        }
    }

    func string(for url: URL, relativeTo base: URL) -> String {
        switch self {
        case .posix: return url.path
        case .fileURL: return url.absoluteString
        case .shellEscaped: return "'" + url.path.replacingOccurrences(of: "'", with: "'\\''") + "'"
        case .relative:
            let prefix = base.path == "/" ? "/" : base.path + "/"
            return url.path.hasPrefix(prefix) ? String(url.path.dropFirst(prefix.count)) : url.path
        case .name: return url.lastPathComponent
        case .nameWithoutExtension: return url.deletingPathExtension().lastPathComponent
        case .parent: return url.deletingLastPathComponent().path
        }
    }
}

/// Actions shared by menus, the toolbar, context menus and the command palette.
extension BrowserSession {
    /// The selection, or the current folder itself when nothing is selected.
    var targetURLs: [URL] {
        let items = selectedItems
        return items.isEmpty ? [model.currentURL] : items.map(\.url)
    }

    // MARK: Tabs and windows

    func openNewTab(at path: String? = nil) {
        router.prepareNextWindow(showing: path ?? defaultNewTabPath, asTabOf: window)
        openBrowserWindow?()
    }

    func openBackgroundTab(at path: String) {
        router.prepareNextWindow(showing: path, asTabOf: window, inBackground: true)
        openBrowserWindow?()
    }

    func moveTabToNewWindow() {
        window?.moveTabToNewWindow(nil)
    }

    func newSmartFolder() {
        editingSmartFolder = SmartFolder(name: String(localized: "New Smart Folder"), rootPath: model.currentPath)
    }

    func openNewWindow(at path: String) {
        router.prepareNextWindow(showing: path, asTabOf: nil)
        openBrowserWindow?()
    }

    var canReopenClosedTab: Bool { !router.recentlyClosed.isEmpty }

    func reopenClosedTab() {
        guard let path = router.popRecentlyClosed() else { return }
        openNewTab(at: path)
    }

    var hasOtherTabs: Bool { (window?.tabbedWindows?.count ?? 1) > 1 }

    func closeOtherTabs() {
        guard let window else { return }
        let others = (window.tabbedWindows ?? []).filter { $0 !== window }
        confirmClosingTabs(others) { others.forEach { $0.performClose(nil) } }
    }

    var hasTabsToTheRight: Bool {
        guard let window, let tabs = window.tabbedWindows, let index = tabs.firstIndex(of: window) else { return false }
        return index < tabs.count - 1
    }

    func closeTabsToTheRight() {
        guard let window, let tabs = window.tabbedWindows, let index = tabs.firstIndex(of: window) else { return }
        let right = Array(tabs[(index + 1)...])
        confirmClosingTabs(right) { right.forEach { $0.performClose(nil) } }
    }

    // MARK: Export

    /// Saves the names in the current list, one per line, to a file the user chooses.
    func exportListing() {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = FileManager.default.displayName(atPath: model.currentPath) + ".txt"
        panel.allowedContentTypes = [.plainText]
        let lines = model.displayed.map { ($0.relativePath ?? "") + $0.name + ($0.isDirectory ? "/" : "") }
        let write: (URL) -> Void = { [model] url in
            do { try Data((lines.joined(separator: "\n") + "\n").utf8).write(to: url, options: .atomic) }
            catch { model.reportError(error, path: url.path) }
        }
        if let window {
            panel.beginSheetModal(for: window) { response in
                if response == .OK, let url = panel.url { write(url) }
            }
        } else if panel.runModal() == .OK, let url = panel.url {
            write(url)
        }
    }

    // MARK: Paths

    func copyPaths(_ format: PathFormat) {
        let text = targetURLs.map { format.string(for: $0, relativeTo: model.currentURL) }.joined(separator: "\n")
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
    }

    func navigate(to directory: FileManager.SearchPathDirectory, domain: FileManager.SearchPathDomainMask = .userDomainMask) {
        guard let url = FileManager.default.urls(for: directory, in: domain).first else { return }
        model.navigate(to: url.path)
    }

    // MARK: Info and preview

    func showInfo() {
        // One window per item for a few items; a single summary window for many.
        let urls = targetURLs
        if urls.count <= 3 {
            urls.forEach { openInfoWindow?(InfoTarget(urls: [$0])) }
        } else {
            openInfoWindow?(InfoTarget(urls: urls))
        }
    }

    func toggleQuickLook() {
        guard let panel = QLPreviewPanel.shared() else { return }
        if QLPreviewPanel.sharedPreviewPanelExists(), panel.isVisible {
            panel.orderOut(nil)
        } else {
            // The panel takes its content from the first responder: the file list.
            if let fileListView { window?.makeFirstResponder(fileListView) }
            panel.makeKeyAndOrderFront(nil)
        }
    }

    // MARK: Developer

    static var terminalApplicationURL: URL? {
        if let path = UserDefaults.standard.string(forKey: PreferenceKey.terminalApplication),
           FileManager.default.fileExists(atPath: path) {
            return URL(fileURLWithPath: path)
        }
        return NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.apple.Terminal")
    }

    /// Opens the selected folder (or the current one) in the preferred terminal.
    func openInTerminal() {
        let folder = selectedItems.first(where: \.isDirectory)?.url ?? model.currentURL
        guard let terminal = Self.terminalApplicationURL else {
            model.report(String(localized: "No terminal application was found."))
            return
        }
        NSWorkspace.shared.open([folder], withApplicationAt: terminal,
                                configuration: NSWorkspace.OpenConfiguration()) { [weak self] _, error in
            guard let error else { return }
            let message = error.localizedDescription
            Task { @MainActor in self?.model.report(message) }
        }
    }

    // MARK: Favorites and templates

    func toggleFavorite(_ path: String) {
        if favorites.contains(path) { favorites.remove(path) } else { favorites.add(path) }
    }

    func createFile(from template: FileTemplate) {
        do { model.createFile(named: template.fileName, contents: try template.contents()) }
        catch { model.reportError(error, path: template.sourceURL?.path ?? template.fileName) }
    }

    func showTemplatesFolder() {
        do { NSWorkspace.shared.open(try templates.ensureDirectory()) }
        catch { model.report(error.localizedDescription) }
    }
}
