import OSLog
import AppKit
import OSLog
import Sparkle

final class AppDelegate: NSObject, NSApplicationDelegate {
    let services = AppServices()

    // Owned here (reference type, app-lifetime) so the Sparkle scheduler is never torn down.
    let updaterController = SPUStandardUpdaterController(
        startingUpdater: true,
        updaterDelegate: nil,
        userDriverDelegate: nil
    )

    func applicationDidFinishLaunching(_ notification: Notification) {
        services.start()
        AppAppearance.current.apply()
        NSApp.servicesProvider = self
        NSUpdateDynamicServices()
        if UserDefaults.standard.bool(forKey: PreferenceKey.useAsDefaultFolderHandler) {
            DefaultFolderHandler.register(enabled: true)
        }
        Log.lifecycle.info("Launched")
    }

    // MARK: - Services menu ("Open with Win Finder")

    // The selector is named by NSMessage in Info.plist.
    @objc func openFolder(_ pboard: NSPasteboard, userData: String,
                          error: AutoreleasingUnsafeMutablePointer<NSString?>) {
        guard let url = FileClipboard.fileURLs(on: pboard).first else { return }
        show(url)
    }

    func application(_ application: NSApplication, open urls: [URL]) {
        for url in urls {
            if url.scheme == "winfinder" {
                handleSchemeURL(url)
            } else if url.isFileURL {
                show(url)
                break
            }
        }
    }

    // MARK: - URL scheme: winfinder://reveal?path=…&select=…

    private func handleSchemeURL(_ url: URL) {
        guard let components = URLComponents(url: url, resolvingAgainstBaseURL: false),
              let host = components.host, host == "reveal" || host == "open",
              let path = components.queryItems?.first(where: { $0.name == "path" })?.value, !path.isEmpty
        else {
            Log.lifecycle.error("Ignored malformed winfinder:// URL")
            return
        }
        let select = components.queryItems?.first(where: { $0.name == "select" })?.value
        services.router.open(.init(path: path, selecting: select?.isEmpty == false ? select : nil))
    }

    /// Shows a folder, or the folder containing a file with that file selected.
    private func show(_ url: URL) {
        if (try? url.resourceValues(forKeys: [.isDirectoryKey]))?.isDirectory == true {
            services.router.open(.init(path: url.path))
        } else {
            services.router.open(.init(path: url.deletingLastPathComponent().path, selecting: url.path))
        }
        NSApp.activate()
    }
}
