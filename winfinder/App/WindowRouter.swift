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
