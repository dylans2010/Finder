import AppKit
import SwiftUI

/// Reports the `NSWindow` hosting a SwiftUI view, for AppKit APIs that need one.
struct WindowReader: NSViewRepresentable {
    let onChange: (NSWindow?) -> Void

    func makeNSView(context: Context) -> NSView { TrackingView(onChange: onChange) }

    func updateNSView(_ nsView: NSView, context: Context) {}

    private final class TrackingView: NSView {
        let onChange: (NSWindow?) -> Void

        init(onChange: @escaping (NSWindow?) -> Void) {
            self.onChange = onChange
            super.init(frame: .zero)
        }

        @available(*, unavailable)
        required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            onChange(window)
        }
    }
}
