import AppKit
import Quartz
import SwiftUI

/// Keyboard focus and Quick Look for views drawn in SwiftUI (columns, gallery,
/// icons). Quick Look takes its content from the first responder, which a SwiftUI
/// view cannot be, so this invisible AppKit view registers itself as the session's
/// file list: `toggleQuickLook()` makes it first responder, and it hands keys it
/// receives (from the window or from the preview panel) to `onKey`.
struct FileKeyResponder: NSViewRepresentable {
    let session: BrowserSession
    /// Returns true when the key was handled.
    let onKey: (NSEvent) -> Bool
    let previewURLs: () -> [URL]

    func makeNSView(context: Context) -> FileKeyResponderView {
        let view = FileKeyResponderView()
        view.session = session
        return view
    }

    func updateNSView(_ view: FileKeyResponderView, context: Context) {
        view.session = session
        view.onKey = onKey
        view.previewURLs = previewURLs
    }
}

final class FileKeyResponderView: NSView, QLPreviewPanelDataSource, QLPreviewPanelDelegate {
    weak var session: BrowserSession?
    var onKey: (NSEvent) -> Bool = { _ in false }
    var previewURLs: () -> [URL] = { [] }

    override var acceptsFirstResponder: Bool { true }

    // Clicks belong to the SwiftUI content around this view.
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        guard let session else { return }
        if window != nil {
            session.fileListView = self
        } else if session.fileListView === self {
            session.fileListView = nil
        }
    }

    override func keyDown(with event: NSEvent) {
        if onKey(event) { return }
        super.keyDown(with: event)
    }

    /// Takes keyboard focus, e.g. after a click on an item.
    func focus() {
        guard window?.firstResponder !== self else { return }
        window?.makeFirstResponder(self)
    }

    // AppKit declares these hooks without actor isolation but always calls them on the main thread.
    nonisolated override func acceptsPreviewPanelControl(_ panel: QLPreviewPanel!) -> Bool { true }

    nonisolated override func beginPreviewPanelControl(_ panel: QLPreviewPanel!) {
        MainActor.assumeIsolated {
            let panel = QLPreviewPanel.shared()
            panel?.dataSource = self
            panel?.delegate = self
        }
    }

    nonisolated override func endPreviewPanelControl(_ panel: QLPreviewPanel!) {
        MainActor.assumeIsolated {
            let panel = QLPreviewPanel.shared()
            panel?.dataSource = nil
            panel?.delegate = nil
        }
    }

    func numberOfPreviewItems(in panel: QLPreviewPanel!) -> Int { previewURLs().count }

    func previewPanel(_ panel: QLPreviewPanel!, previewItemAt index: Int) -> QLPreviewItem! {
        let urls = previewURLs()
        return urls.indices.contains(index) ? urls[index] as NSURL : nil
    }

    /// Arrow keys in the preview move the selection in the view behind it.
    func previewPanel(_ panel: QLPreviewPanel!, handle event: NSEvent!) -> Bool {
        guard event.type == .keyDown, (123...126).contains(event.keyCode) else { return false }
        return onKey(event)
    }
}

/// Key codes the SwiftUI-drawn views handle.
nonisolated enum FileKey {
    case left, right, up, down, open, quickLook, trash

    init?(keyCode: UInt16, modifiers: NSEvent.ModifierFlags) {
        guard modifiers.intersection([.command, .option, .control]).isEmpty else { return nil }
        switch keyCode {
        case 123: self = .left
        case 124: self = .right
        case 125: self = .down
        case 126: self = .up
        case 36, 76: self = .open
        case 49: self = .quickLook
        case 51, 117: if modifiers.contains(.shift) { return nil }; self = .trash
        default: return nil
        }
    }
}

extension BrowserSession {
    /// Gives keyboard focus to the window's file view.
    func focusFileList() {
        if let view = fileListView as? FileKeyResponderView { view.focus() }
        else if let view = fileListView { window?.makeFirstResponder(view) }
    }

    /// Refreshes an open Quick Look panel after the selection moved.
    func reloadQuickLookIfVisible() {
        guard QLPreviewPanel.sharedPreviewPanelExists(), let panel = QLPreviewPanel.shared(), panel.isVisible else { return }
        panel.reloadData()
    }
}
