import SwiftUI

/// Liquid Glass with native fallbacks. Glass is system-rendered on macOS 26 and
/// later (where it also honours Reduce Transparency and Increase Contrast);
/// earlier systems get the standard control appearance instead of an imitation.
extension View {
    /// Background for a navigation control that floats above content.
    @ViewBuilder
    func navigationControlBackground() -> some View {
        if #available(macOS 26.0, *) {
            glassEffect(.regular, in: .capsule)
        } else {
            background(.quaternary, in: .capsule)
        }
    }

    /// Style for the primary action of a sheet or dialog.
    @ViewBuilder
    func primaryActionButtonStyle() -> some View {
        if #available(macOS 26.0, *) {
            buttonStyle(.glassProminent)
        } else {
            buttonStyle(.borderedProminent)
        }
    }

    /// Style for a secondary action that sits on a bar over content.
    @ViewBuilder
    func barActionButtonStyle() -> some View {
        if #available(macOS 26.0, *) {
            buttonStyle(.glass)
        } else {
            buttonStyle(.bordered)
        }
    }
}
