import SwiftUI

/// Leave room for the floating tab bar at the scroll boundary without
/// preventing content from scrolling behind the glass.
private struct TabBarScrollClearance: ViewModifier {
    @Environment(\.tabBarClearance) private var clearance

    func body(content: Content) -> some View {
        content
            .contentMargins(.bottom, clearance, for: .scrollContent)
            .contentMargins(.bottom, clearance, for: .scrollIndicators)
    }
}

extension View {
    func tabBarScrollClearance() -> some View {
        modifier(TabBarScrollClearance())
    }
}
