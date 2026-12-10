import AppKit
import SwiftUI

/// The path bar's text-entry mode: an `NSTextField` that takes keyboard focus as
/// soon as it is shown, which SwiftUI's focus state cannot do reliably for a view
/// that has only just been inserted.
struct PathTextField: NSViewRepresentable {
    let initialText: String
    /// Returns whether the path was accepted; if not, the field stays open.
    let onSubmit: (String) -> Bool
    let onCancel: () -> Void

    func makeCoordinator() -> Coordinator { Coordinator(parent: self) }

    func makeNSView(context: Context) -> NSTextField {
        let field = FocusingTextField(string: initialText)
        field.isBordered = false
        field.drawsBackground = false
        field.focusRingType = .none
        field.lineBreakMode = .byTruncatingHead
        field.cell?.usesSingleLineMode = true
        field.cell?.isScrollable = true
        field.delegate = context.coordinator
        field.setAccessibilityLabel(String(localized: "Path"))
        return field
    }

    func updateNSView(_ field: NSTextField, context: Context) {
        context.coordinator.parent = self
    }

    private final class FocusingTextField: NSTextField {
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            window?.makeFirstResponder(self)
        }
    }

    final class Coordinator: NSObject, NSTextFieldDelegate {
        var parent: PathTextField
        private var isFinished = false

        init(parent: PathTextField) { self.parent = parent }

        func control(_ control: NSControl, textView: NSTextView, doCommandBy commandSelector: Selector) -> Bool {
            switch commandSelector {
            case #selector(NSResponder.insertNewline(_:)):
                if parent.onSubmit(control.stringValue) { isFinished = true } else { NSSound.beep() }
                return true
            case #selector(NSResponder.cancelOperation(_:)):
                finish()
                return true
            default:
                return false
            }
        }

        // Clicking elsewhere leaves edit mode, like the address bar it is modelled on.
        func controlTextDidEndEditing(_ notification: Notification) {
            finish()
        }

        private func finish() {
            guard !isFinished else { return }
            isFinished = true
            parent.onCancel()
        }
    }
}
