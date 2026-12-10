import OSLog
import AppKit

/// Delivers "show this folder" requests (URL scheme, Services menu, folder-open
/// events) to the frontmost browser window, or holds them until one exists.
final class WindowRouter {
    struct Request {
        var path: String
        var selecting: String?
    }

    private struct WeakSession {
        weak var session: BrowserSession?
    }

    private var sessions: [WeakSession] = []
    private var pending: Request?
    /// The window a browser window that is about to open should join as a tab.
    private weak var pendingTabHost: NSWindow?
    private var pendingTabInBackground = false
    /// Folders of recently closed windows and tabs, most recent last.
    private(set) var recentlyClosed: [String] = []
    private static let recentlyClosedLimit = 20

    func register(_ session: BrowserSession) {
        sessions.removeAll { $0.session == nil || $0.session === session }
        sessions.append(WeakSession(session: session))
        if let request = pending {
            pending = nil
            deliver(request, to: session)
        }
    }

    func unregister(_ session: BrowserSession) {
        sessions.removeAll { $0.session == nil || $0.session === session }
        recentlyClosed.append(session.model.currentPath)
        recentlyClosed.removeFirst(max(0, recentlyClosed.count - Self.recentlyClosedLimit))
    }

    func popRecentlyClosed() -> String? {
        recentlyClosed.popLast()
    }

    /// Sets what the next browser window to open should show, and optionally the
    /// window it should become a tab of.
    func prepareNextWindow(showing path: String?, asTabOf host: NSWindow?, inBackground: Bool = false) {
        pending = path.map { Request(path: $0) }
        pendingTabHost = host
        pendingTabInBackground = inBackground
    }

    /// Called when a new browser window has its `NSWindow`.
    func attach(_ window: NSWindow) {
        guard let host = pendingTabHost, host !== window else { return }
        pendingTabHost = nil
        host.addTabbedWindow(window, ordered: .above)
        // A background tab joins the group but the tab the user was in stays selected.
        (pendingTabInBackground ? host : window).makeKeyAndOrderFront(nil)
        pendingTabInBackground = false
    }

    func open(_ request: Request) {
        let live = sessions.compactMap(\.session)
        guard let target = live.first(where: { $0.window?.isKeyWindow == true })
                ?? live.first(where: { $0.window?.isMainWindow == true })
                ?? live.last else {
            pending = request
            return
        }
        deliver(request, to: target)
        target.window?.makeKeyAndOrderFront(nil)
    }

    private func deliver(_ request: Request, to session: BrowserSession) {
        guard session.model.navigate(to: request.path) else {
            Log.lifecycle.error("Ignored request to open a path that is not a folder")
            return
        }
        if let selecting = request.selecting {
            session.model.pendingSelectURL = URL(fileURLWithPath: selecting)
            session.model.reload()
        }
    }
}
