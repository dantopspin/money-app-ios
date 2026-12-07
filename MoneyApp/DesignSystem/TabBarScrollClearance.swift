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

/// Reserves bottom scroll clearance on pushed inset-grouped `List` destinations
/// (`ChartsView`, `NetWorthView`, `DebtsView`) via `safeAreaInset`, where
/// `UICollectionView` otherwise ignores `.contentMargins(.bottom, ..., for: .scrollContent)`
/// and snaps the final card back behind `AppTabBar` on release.
private struct TabBarPushedListClearance: ViewModifier {
    @Environment(\.tabBarClearance) private var clearance

    func body(content: Content) -> some View {
        content
            .safeAreaInset(edge: .bottom, spacing: 0) {
                if clearance > 0 {
                    Color.clear
                        .frame(height: clearance)
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                }
            }
    }
}

extension View {
    func tabBarScrollClearance() -> some View {
        modifier(TabBarScrollClearance())
    }

    func tabBarPushedListClearance() -> some View {
        modifier(TabBarPushedListClearance())
    }
}
