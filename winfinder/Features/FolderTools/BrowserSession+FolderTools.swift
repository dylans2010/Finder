import AppKit
import OSLog
import UniformTypeIdentifiers

/// A Folder Tools sheet and the folder it works on.
enum FolderToolsSheet: Identifiable {
    case customize(URL)
    case find(URL)
    case copyStructure(URL)
    case createStructure(URL)

    var id: String {
        switch self {
        case .customize(let url): "customize:" + url.path
        case .find(let url): "find:" + url.path
        case .copyStructure(let url): "copyStructure:" + url.path
        case .createStructure(let url): "createStructure:" + url.path
        }
    }
}

extension BrowserSession {
    /// The single selected folder, or the current folder when nothing is selected.
    var folderToolsTarget: URL? {
        let items = selectedItems
        if items.isEmpty { return model.smartFolder == nil ? model.currentURL : nil }
        guard items.count == 1, items[0].isDirectory else { return nil }
        return items[0].url
    }

    func showFolderTool(_ make: (URL) -> FolderToolsSheet) {
        guard let target = folderToolsTarget else { return }
        folderToolsSheet = make(target)
    }

    /// Applies a customized folder's default sort and view mode after navigating.
    func applyFolderCustomization(for path: String) {
        guard model.smartFolder == nil, let customization = folderCustomizations.customization(for: path) else { return }
        if let sort = customization.sort { model.sort = sort }
        if let mode = customization.viewMode.flatMap(BrowserViewMode.init(rawValue:)) { viewMode = mode }
    }

    /// The window title: the Win Finder display name if the folder has one.
    var folderToolsTitle: String? {
        guard model.smartFolder == nil else { return nil }
        return folderCustomizations.customization(for: model.currentPath)?.displayName
    }

    var folderToolsSubtitle: String {
        guard model.smartFolder == nil else { return "" }
        return folderCustomizations.customization(for: model.currentPath)?.details ?? ""
    }

    /// Shows `url` in this window's list, selected.
    func revealInList(_ url: URL) {
        let parent = url.deletingLastPathComponent().path
        guard model.navigate(to: parent) else {
            model.report(String(localized: "Folder Unavailable"))
            return
        }
        model.searchText = ""
        model.pendingSelectURL = url
        model.reload()
    }

    // MARK: Finder icon

    /// Lets the user pick an image and, after confirming, sets it as the folder's
    /// custom icon, which every app (including Finder) shows.
    func chooseFinderIcon() {
        guard let folder = folderToolsTarget else { return }
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.image]
        panel.allowsMultipleSelection = false
        panel.message = String(format: String(localized: "Choose an image to use as the icon of “%@”."),
                               FileManager.default.displayName(atPath: folder.path))
        let handle: (URL) -> Void = { [weak self] imageURL in
            guard let self else { return }
            self.confirmIconChange(
                for: folder,
                message: String(localized: "This changes the folder on disk: Finder and every other app will show the new icon. You can remove it later with Remove Finder Icon."),
                confirmTitle: String(localized: "Set Icon")) {
                    self.setFinderIcon(from: imageURL, for: folder)
                }
        }
        if let window {
            panel.beginSheetModal(for: window) { response in
                if response == .OK, let url = panel.url { handle(url) }
            }
        } else if panel.runModal() == .OK, let url = panel.url {
            handle(url)
        }
    }

    func removeFinderIcon() {
        guard let folder = folderToolsTarget else { return }
        // A folder's custom icon lives in the hidden "Icon\r" file inside it.
        guard FileManager.default.fileExists(atPath: folder.appendingPathComponent("Icon\r").path) else {
            model.report(String(format: String(localized: "“%@” has no custom icon."), FileManager.default.displayName(atPath: folder.path)))
            return
        }
        confirmIconChange(
            for: folder,
            message: String(localized: "This changes the folder on disk: Finder and every other app will show the standard folder icon again."),
            confirmTitle: String(localized: "Remove Icon")) { [weak self] in
                self?.setFinderIcon(from: nil, for: folder)
            }
    }

    private func confirmIconChange(for folder: URL, message: String, confirmTitle: String, onConfirm: @escaping () -> Void) {
        let alert = NSAlert()
        alert.messageText = String(format: String(localized: "Change the Finder icon of “%@”?"),
                                   FileManager.default.displayName(atPath: folder.path))
        alert.informativeText = message
        alert.addButton(withTitle: confirmTitle)
        alert.addButton(withTitle: String(localized: "Cancel"))
        if let window {
            alert.beginSheetModal(for: window) { response in
                if response == .alertFirstButtonReturn { onConfirm() }
            }
        } else if alert.runModal() == .alertFirstButtonReturn {
            onConfirm()
        }
    }

    private func setFinderIcon(from imageURL: URL?, for folder: URL) {
        Task { [weak self] in
            let failure = await Self.applyIcon(from: imageURL, to: folder)
            guard let self else { return }
            if let failure {
                self.model.report(folder.path + ": " + failure)
            } else {
                Log.fileOperations.notice("Changed the custom icon of \(folder.path, privacy: .private)")
                self.model.reload()
            }
        }
    }

    /// Reads the image and writes the icon off the main actor; returns a failure message.
    @concurrent
    private nonisolated static func applyIcon(from imageURL: URL?, to folder: URL) async -> String? {
        var image: NSImage?
        if let imageURL {
            guard let loaded = NSImage(contentsOf: imageURL), loaded.isValid else {
                return String(format: String(localized: "“%@” is not an image that can be used as an icon."), imageURL.lastPathComponent)
            }
            image = loaded
        }
        return NSWorkspace.shared.setIcon(image, forFile: folder.path, options: []) ? nil : String(localized: "The icon could not be changed.")
    }
}
