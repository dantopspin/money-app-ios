import SwiftUI

/// Small breathing room above the tab bar. MainTabView reserves its full
/// intrinsic height outside the tab viewport, so scrolling never pays for it twice.
private struct TabBarScrollClearance: ViewModifier {
    @Environment(\.tabBarClearance) private var clearance

    func body(content: Content) -> some View {
        let extra: CGFloat = clearance > 0 ? 12 : 0
        content
            .contentMargins(.bottom, extra, for: .scrollContent)
            .contentMargins(.bottom, extra, for: .scrollIndicators)
    }
}

/// An explicit trailing inset for pushed Lists. In the real tab shell this is
/// only breathing room; a standalone host can supply its own required clearance.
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

extension View {
    func tabBarScrollClearance() -> some View {
        modifier(TabBarScrollClearance())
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
