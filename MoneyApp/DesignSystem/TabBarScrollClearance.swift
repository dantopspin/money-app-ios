import SwiftUI

/// Small breathing room above the native `.safeAreaInset(edge: .bottom)` tab bar
/// without double-padding the tab bar height itself.
private struct TabBarScrollClearance: ViewModifier {
    @Environment(\.tabBarClearance) private var clearance

    func body(content: Content) -> some View {
        let extra: CGFloat = clearance > 0 ? 12 : 0
        content
            .contentMargins(.bottom, extra, for: .scrollContent)
            .contentMargins(.bottom, extra, for: .scrollIndicators)
    }
}

/// Ensures pushed inset-grouped Lists (including `.navigationTransition(.zoom)` destinations
/// such as `ChartsView`, where UIKit/SwiftUI zoom transitions do not propagate the outer
/// `.safeAreaInset(edge: .bottom)` into the pushed collection view) always settle with
/// their final content strictly above `AppTabBar`.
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
    static var chartsFinalCardFrame: CGRect = .zero

    static func reset() {
        appTabBarFrame = .zero
        chartsFinalCardFrame = .zero
    }
}
#endif
