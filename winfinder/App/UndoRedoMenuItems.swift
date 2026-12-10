import AppKit
import SwiftUI

/// Tracks whether the key window is editing text, so Edit ▸ Undo can leave text
/// fields their own undo. Checked after each event-loop pass; cheap, and only
/// changes are published.
@Observable
final class TextEditingMonitor {
    static let shared = TextEditingMonitor()

    private(set) var isEditingText = false
    @ObservationIgnored private var observer: NSObjectProtocol?

    private init() {
        observer = NotificationCenter.default.addObserver(forName: NSApplication.didUpdateNotification, object: nil,
                                                          queue: .main) { _ in
            MainActor.assumeIsolated { TextEditingMonitor.shared.update() }
        }
    }

    static var isTextFirstResponder: Bool { NSApp.keyWindow?.firstResponder is NSText }

    private func update() {
        let editing = Self.isTextFirstResponder
        if editing != isEditingText { isEditingText = editing }
    }
}

/// Edit ▸ Undo and Redo. File operations are undone through `OperationHistory`;
/// while text is being edited the standard `undo:`/`redo:` go to the responder chain.
struct UndoRedoMenuItems: View {
    let session: BrowserSession?
    private var monitor: TextEditingMonitor { .shared }

    var body: some View {
        let editing = monitor.isEditingText
        let history = session?.model.operations
        Button(title(String(localized: "Undo"), history?.undoActionName, editing: editing)) {
            if TextEditingMonitor.isTextFirstResponder || session == nil {
                NSApp.sendAction(Selector(("undo:")), to: nil, from: nil)
            } else if let session, let command = CommandRegistry.command("edit.undo") {
                CommandRegistry.run(command, in: session)
            }
        }
        .keyboardShortcut("z")
        .disabled(!editing && !(history?.canUndo ?? false))

        Button(title(String(localized: "Redo"), history?.redoActionName, editing: editing)) {
            if TextEditingMonitor.isTextFirstResponder || session == nil {
                NSApp.sendAction(Selector(("redo:")), to: nil, from: nil)
            } else if let session, let command = CommandRegistry.command("edit.redo") {
                CommandRegistry.run(command, in: session)
            }
        }
        .keyboardShortcut("z", modifiers: [.command, .shift])
        .disabled(!editing && !(history?.canRedo ?? false))
    }

    private func title(_ verb: String, _ actionName: String?, editing: Bool) -> String {
        guard !editing, let actionName else { return verb }
        return verb + " " + actionName
    }
}
