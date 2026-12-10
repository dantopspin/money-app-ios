import SwiftUI

/// Full measured overlay clearance belongs to scroll content, never the viewport.
/// ScrollView stays full-bleed behind the floating glass.
private struct TabBarScrollClearance: ViewModifier {
    @Environment(\.tabBarClearance) private var clearance

    func body(content: Content) -> some View {
        content
            .contentMargins(.bottom, clearance, for: .scrollContent)
            .contentMargins(.bottom, clearance, for: .scrollIndicators)
    }
}

/// List uses an explicit trailing section rather than relying on inherited
/// content margins across UIKit navigation transitions. Both mechanisms read
/// the same measured overlay clearance; never combine them on the same List.
struct TabBarPushedListClearance: View {
    @Environment(\.tabBarClearance) private var clearance

    var body: some View {
        if clearance > 0 {
            Section {
                Color.clear
                    .frame(height: clearance)
                    .listRowBackground(Color.clear)
                    .listRowInsets(EdgeInsets())
                    .listRowSeparator(.hidden)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            }
        }
    }
}

private struct TabBarIndicatorClearance: ViewModifier {
    @Environment(\.tabBarClearance) private var clearance

    func body(content: Content) -> some View {
        content.contentMargins(.bottom, clearance, for: .scrollIndicators)
    }
}

extension View {
    func tabBarScrollClearance() -> some View {
        modifier(TabBarScrollClearance())
    }

    /// For Lists already using TabBarPushedListClearance: indicators only.
    func tabBarIndicatorClearance() -> some View {
        modifier(TabBarIndicatorClearance())
    }
}

#if DEBUG
@MainActor
enum LayoutGeometryProbe {
    static var appTabBarFrame: CGRect = .zero
    static var tabViewportFrame: CGRect = .zero
    static var chartsFinalCardFrame: CGRect = .zero

    static func reset() {
        appTabBarFrame = .zero
        tabViewportFrame = .zero
        chartsFinalCardFrame = .zero
    }
}
#endif
