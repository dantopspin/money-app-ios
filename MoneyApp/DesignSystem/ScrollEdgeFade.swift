import SwiftUI

/// Softens the trailing edge of a row that scrolls sideways, so a chip cut off at
/// the screen edge reads as more to come rather than as clipped.
///
/// A hard cut mid-word ("Getting arou") is the same picture as a layout bug. The
/// fade is the only thing distinguishing the two at rest, before anyone swipes.
private struct ScrollEdgeFade: ViewModifier {
    /// How wide the fade runs. Enough to read as deliberate, not enough to hide a chip.
    var width: CGFloat = 28
    @Environment(\.layoutDirection) private var layoutDirection

    func body(content: Content) -> some View {
        content.mask {
            GeometryReader { proxy in
                let fraction = min(0.35, width / max(proxy.size.width, 1))
                LinearGradient(
                    stops: [
                        .init(color: .black, location: 0),
                        .init(color: .black, location: 1 - fraction),
                        .init(color: .clear, location: 1),
                    ],
                    startPoint: layoutDirection == .rightToLeft ? .trailing : .leading,
                    endPoint: layoutDirection == .rightToLeft ? .leading : .trailing
                )
            }
        }
    }
}

extension View {
    /// For a sideways row of chips or tiles that runs past the screen edge.
    func scrollEdgeFade(width: CGFloat = 28) -> some View {
        modifier(ScrollEdgeFade(width: width))
    }
}
