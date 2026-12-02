import SwiftUI

extension View {
    /// Align external edges with the system container's horizontal margins.
    @ViewBuilder
    func containerHorizontalMargins() -> some View {
        if #available(iOS 27.1, *) {
            contentMargins(for: .container, edges: .horizontal)
        } else {
            padding(.horizontal)
        }
    }

    /// Preserve edge-to-edge scrolling on 27.0 as well: its padding belongs to
    /// the content, not to the scroll view's viewport.
    @ViewBuilder
    func containerScrollMargins() -> some View {
        if #available(iOS 27.1, *) {
            contentMargins(for: .container, edges: .horizontal)
        } else {
            contentMargins(.horizontal, 16, for: .scrollContent)
        }
    }

    /// iOS 27 made the scroll-edge effect `.hard` by default. Content screens keep
    /// the softer iOS 26 fade under the navigation bar.
    func softTopEdge() -> some View {
        scrollEdgeEffectStyle(.soft, for: .top)
    }

    /// For sheets that are a full-width control at the bottom (the Add keypad,
    /// the voice sheet) with only a Cancel action: keep the bar horizontal on
    /// iPhone Duo instead of moving it to a vertical side bar. iOS 27.1+.
    func horizontalBarsOnly() -> some View {
        modifier(HorizontalBarsOnly())
    }
}

private struct HorizontalBarsOnly: ViewModifier {
    func body(content: Content) -> some View {
        if #available(iOS 27.1, *) {
            content.toolbarVerticalBehavior(.disabled)
        } else {
            content
        }
    }
}
