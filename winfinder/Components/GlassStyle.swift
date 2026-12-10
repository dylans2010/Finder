import SwiftUI

/// Liquid Glass is left to the system: the toolbar, sidebar, menus and sheets get
/// it automatically on macOS 26 and later. The one explicit use is the prominent
/// button of a sheet, which falls back to the standard prominent style earlier.
extension View {
    /// Style for the primary action of a sheet or dialog.
    @ViewBuilder
    func primaryActionButtonStyle() -> some View {
        if #available(macOS 26.0, *) {
            buttonStyle(.glassProminent)
        } else {
            buttonStyle(.borderedProminent)
        }
    }
}
