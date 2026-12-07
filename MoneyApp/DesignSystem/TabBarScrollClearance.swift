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

/// The pushed inset-grouped List must contain the clearance itself: an
/// external inset can be ignored when the collection view settles after a drag.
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
