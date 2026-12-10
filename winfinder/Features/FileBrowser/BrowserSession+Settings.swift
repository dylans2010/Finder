import AppKit
import OSLog

/// Behaviour chosen in Settings that changes how window actions work.
extension BrowserSession {
    // MARK: Opening folders and tabs

    /// Opens one item; a folder goes where the Open Folders In setting says.
    func openSingle(_ item: FileItem) {
        guard item.isDirectory else {
            model.open(item)
            return
        }
        switch FolderOpenBehavior.current(defaults) {
        case .sameWindow: model.open(item)
        case .newTab: openNewTab(at: item.url.path)
        case .newWindow: openNewWindow(at: item.url.path)
        }
    }

    /// The folder New Tab shows when it is not given one.
    var defaultNewTabPath: String {
        switch NewTabLocation.current(defaults) {
        case .currentFolder: model.currentPath
        case .startupLocation: StartupLocation.resolvedPath(defaults: defaults)
        }
    }

    /// Open in New Tab, in the foreground or background as the user prefers.
    func openInPreferredTab(at path: String) {
        if defaults.bool(forKey: PreferenceKey.settingsNewTabsInBackground) {
            openBackgroundTab(at: path)
        } else {
            openNewTab(at: path)
        }
    }

    /// Whether the Delete key asks before moving items to the Trash.
    var confirmsTrash: Bool { defaults.bool(forKey: PreferenceKey.settingsConfirmTrash) }

    /// Runs `close` at once, or after the user confirms when several tabs would
    /// close and the setting asks for that.
    func confirmClosingTabs(_ tabs: [NSWindow], then close: @escaping () -> Void) {
        guard tabs.count > 1, defaults.bool(forKey: PreferenceKey.settingsConfirmClosingTabs) else {
            close()
            return
        }
        let alert = NSAlert()
        alert.messageText = String(format: String(localized: "Close %lld tabs?"), tabs.count)
        alert.informativeText = String(localized: "You can reopen closed tabs one at a time with Reopen Closed Tab.")
        alert.addButton(withTitle: String(localized: "Close Tabs"))
        alert.addButton(withTitle: String(localized: "Cancel"))
        let handle: (NSApplication.ModalResponse) -> Void = { response in
            if response == .alertFirstButtonReturn { close() }
        }
        if let window {
            alert.beginSheetModal(for: window, completionHandler: handle)
        } else {
            handle(alert.runModal())
        }
    }

    // MARK: Editor

    /// The editor chosen in Settings ▸ Developer, if it is still installed.
    var preferredEditorURL: URL? {
        guard let path = defaults.string(forKey: PreferenceKey.settingsPreferredEditor), !path.isEmpty,
              FileManager.default.fileExists(atPath: path) else { return nil }
        return URL(fileURLWithPath: path)
    }

    /// Opens the selected items in the preferred editor.
    func openInEditor() {
        let urls = selectedItems.map(\.url)
        guard !urls.isEmpty, let editor = preferredEditorURL else { return }
        NSWorkspace.shared.open(urls, withApplicationAt: editor,
                                configuration: NSWorkspace.OpenConfiguration()) { [weak self] _, error in
            guard let error else { return }
            let message = error.localizedDescription
            Log.lifecycle.error("Open in Editor failed: \(message, privacy: .public)")
            Task { @MainActor in self?.model.report(message) }
        }
    }
}
