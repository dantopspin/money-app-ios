import SwiftUI

/// Unified native scrolling policy for Koppi's three primary vertical scroll contexts.
///
/// Each screen keeps its native SwiftUI primitive (`ScrollView`, `List`, or `Form`)
/// and native OS scroll physics, while sharing one centralized contract for edge
/// treatment, floating tab-bar clearance, scroll indicators, bounce, and keyboard dismissal.
enum KoppiScrollSurface: Equatable {
    /// Primary vertical `ScrollView` dashboards behind `AppTabBar` (`TodayView`, `PlanView`).
    /// Full-bleed viewport with measured content + indicator bottom margins and soft top/bottom edges.
    case dashboard
    /// Native `List` surfaces behind `AppTabBar` (`HistoryView` + pushed tab destinations).
    /// Pair with `TabBarPushedListClearance()` inside the `List` body (retained for UIKit zoom/push transitions);
    /// this policy owns indicator clearance, soft top/bottom edges, and interactive keyboard dismissal.
    case collectionList
    /// Settings and detail `List`/`Form`/`ScrollView` screens where `AppTabBar` is hidden (`tabBarClearance == 0`).
    case detailList
    /// Modal `Form` or `ScrollView` sheets with interactive keyboard dismissal and optional content-sized bounce.
    case modalForm(bounceBasedOnSize: Bool = false)

    var appliesBottomSoftEdge: Bool {
        switch self {
        case .dashboard, .collectionList: true
        case .detailList, .modalForm: false
        }
    }

    var appliesContentTabBarClearance: Bool {
        self == .dashboard
    }

    var appliesIndicatorTabBarClearance: Bool {
        switch self {
        case .dashboard, .collectionList: true
        case .detailList, .modalForm: false
        }
    }

    var usesContentSizedBounce: Bool {
        if case .modalForm(let basedOnSize) = self { return basedOnSize }
        return false
    }
}

private struct KoppiScrollSurfaceModifier: ViewModifier {
    let surface: KoppiScrollSurface
    let reservesTabBarClearance: Bool
    @Environment(\.tabBarClearance) private var clearance

    private var effectiveClearance: CGFloat {
        reservesTabBarClearance ? clearance : 0
    }

    @ViewBuilder
    func body(content: Content) -> some View {
        let styled = content
            .scrollIndicators(.automatic)
            .scrollDismissesKeyboard(.interactively)
            .softTopEdge()

        switch surface {
        case .dashboard:
            styled
                .softBottomEdge()
                .contentMargins(.bottom, effectiveClearance, for: .scrollContent)
                .contentMargins(.bottom, effectiveClearance, for: .scrollIndicators)
        case .collectionList:
            styled
                .softBottomEdge()
                .contentMargins(.bottom, effectiveClearance, for: .scrollIndicators)
        case .detailList:
            styled
        case .modalForm(let basedOnSize):
            if basedOnSize {
                styled.scrollBounceBehavior(.basedOnSize)
            } else {
                styled
            }
        }
    }
}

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
    /// Applies Koppi's unified native scrolling contract for the given surface context.
    func koppiScrollSurface(
        _ surface: KoppiScrollSurface,
        reservesTabBarClearance: Bool = true
    ) -> some View {
        modifier(KoppiScrollSurfaceModifier(surface: surface, reservesTabBarClearance: reservesTabBarClearance))
    }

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
