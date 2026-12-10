import AppKit
import Observation

/// The split view (View ▸ Show Split View): a second, independent pane beside the
/// window's own. The second pane is a full `BrowserSession` with its own model,
/// so its folder, history, selection and sort are its own, and its list,
/// context menu and dialogs work as in any window. Both sessions share this
/// object.
///
/// Menu-bar commands act on the window's session. So that a command can never
/// act on a selection in the pane the user is not working in, clicking into one
/// pane clears the other pane's selection; the pane commands below act on the
/// pane that was clicked last.
@Observable
final class SplitViewState {
    var isShown = false {
        didSet { if !isShown { isSecondaryActive = false } }
    }
    private(set) var secondary: BrowserSession?
    private(set) var isSecondaryActive = false

    @ObservationIgnored weak var primary: BrowserSession?
    @ObservationIgnored weak var primaryPaneView: NSView?
    @ObservationIgnored weak var secondaryPaneView: NSView?
    @ObservationIgnored private var clickMonitor: Any?

    func attach(_ pane: BrowserSession) {
        detach()
        secondary = pane
        clickMonitor = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] event in
            self?.noteClick(event)
            return event
        }
    }

    /// Removes the second pane and stops its background work.
    func detach() {
        if let clickMonitor { NSEvent.removeMonitor(clickMonitor) }
        clickMonitor = nil
        secondary?.model.stop()
        secondary = nil
        isSecondaryActive = false
    }

    func setSecondaryActive(_ active: Bool) {
        guard active != isSecondaryActive, secondary != nil else { return }
        isSecondaryActive = active
        if active { primary?.model.selection = [] } else { secondary?.model.selection = [] }
    }

    private func noteClick(_ event: NSEvent) {
        guard let secondaryView = secondaryPaneView, event.window === secondaryView.window else { return }
        if Self.contains(secondaryView, event) {
            setSecondaryActive(true)
        } else if let primaryView = primaryPaneView, Self.contains(primaryView, event) {
            setSecondaryActive(false)
        }
    }

    private static func contains(_ view: NSView, _ event: NSEvent) -> Bool {
        view.bounds.contains(view.convert(event.locationInWindow, from: nil))
    }

    // MARK: Pane commands

    /// The pane a command invoked from `session` acts on: the second pane's own
    /// context menu acts on it; the window's menus act on the active pane.
    func sourcePane(for session: BrowserSession) -> BrowserSession? {
        guard isShown, let secondary else { return nil }
        if session === secondary { return secondary }
        return isSecondaryActive ? secondary : (primary ?? session)
    }

    func otherPane(for session: BrowserSession) -> BrowserSession? {
        guard let source = sourcePane(for: session), let secondary else { return nil }
        return source === secondary ? (primary ?? session) : secondary
    }

    func canTransfer(from session: BrowserSession, copy: Bool) -> Bool {
        guard let source = sourcePane(for: session), let destination = otherPane(for: session),
              !source.model.selectedItems.isEmpty, !source.model.isTransferring,
              destination.model.smartFolder == nil, destination.model.loadFailure == nil else { return false }
        // Moving items into the folder they are already in does nothing.
        return copy || source.model.currentURL.standardizedFileURL != destination.model.currentURL.standardizedFileURL
    }

    /// Copies or moves the source pane's selection into the other pane's folder.
    func transfer(from session: BrowserSession, copy: Bool) {
        guard canTransfer(from: session, copy: copy),
              let source = sourcePane(for: session), let destination = otherPane(for: session) else { return }
        source.model.moveFiles(source.model.selectedItems.map(\.url), to: destination.model.currentPath, copy: copy)
    }

    var canSwap: Bool { isShown && secondary != nil && primary != nil }

    /// Exchanges the two panes' folders.
    func swap() {
        guard canSwap, let primary, let secondary else { return }
        let left = primary.model.currentPath
        let right = secondary.model.currentPath
        guard left != right else { return }
        primary.model.navigate(to: right)
        secondary.model.navigate(to: left)
    }
}
