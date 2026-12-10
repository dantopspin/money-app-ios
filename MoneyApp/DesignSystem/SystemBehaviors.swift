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

    /// Swipe actions on rows inside a `ScrollView` (iOS 27+).
    @ViewBuilder
    func koppiSwipeActionsContainer() -> some View {
        if #available(iOS 27.0, *) {
            swipeActionsContainer()
        } else {
            self
        }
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

/// A functional floating surface, never a content-card material.
/// Respect Reduce Transparency explicitly while keeping the same silhouette.
private struct KoppiFunctionalSurface: ViewModifier {
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    var interactive: Bool

    @ViewBuilder
    func body(content: Content) -> some View {
        if reduceTransparency {
            content.background(Palette.paper, in: .capsule)
                .overlay { Capsule().strokeBorder(Palette.ash, lineWidth: 1).allowsHitTesting(false) }
        } else if interactive {
            content.glassEffect(.regular.interactive(), in: .capsule)
        } else {
            content.glassEffect(.regular, in: .capsule)
        }
    }
}

extension View {
    func koppiFunctionalSurface(interactive: Bool = false) -> some View {
        modifier(KoppiFunctionalSurface(interactive: interactive))
    }
}
