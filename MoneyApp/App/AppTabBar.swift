import SwiftUI

/// The bottom bar from the design boards: a glass pill with Today, History and Plan,
/// and beside it a separate violet + that the Add menu grows up out of.
/// The system tab bar is hidden; TabView still holds each tab's state.
struct AppTabBar: View {
    @Binding var selection: AppTab
    let onCapture: @MainActor (CaptureMode) -> Void
    /// Counts new payments saved. The + bounces as the Add sheet lands back in it:
    /// the save went where the sheet came from.
    var saves = 0
    var entranceSettled = true
    var onRetap: @MainActor (AppTab) -> Void = { _ in }
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Namespace private var glass
    @Environment(\.zoomNamespace) private var zoomNamespace

    static let tabs: [(tab: AppTab, title: LocalizedStringResource, icon: String)] = [
        (.today, "Today", "house.fill"),
        (.history, "History", "clock.arrow.circlepath"),
        (.plan, "Plan", "calendar"),
    ]

    var body: some View {
        KoppiGlassEffectContainer(spacing: 8) {
            let stacked = dynamicTypeSize.isAccessibilitySize
            let layout = stacked ? AnyLayout(VStackLayout(alignment: .trailing, spacing: 8)) : AnyLayout(HStackLayout(alignment: .bottom, spacing: 12))
            layout {
                let tabLayout = stacked ? AnyLayout(VStackLayout(spacing: 2)) : AnyLayout(HStackLayout(spacing: 2))
                tabLayout {
                    ForEach(Self.tabs, id: \.tab) { item in
                        tabButton(item)
                    }
                }
                .padding(4)
                .frame(maxWidth: .infinity)
                .frame(minHeight: 54)
                .koppiFunctionalSurface()
                // Spring animation stays strictly on the active tab pill, never on tab content.
                .animation(reduceMotion ? nil : .appSnappy, value: selection)

                plusButton
            }
        }
        .containerHorizontalMargins()
    }

    private func tabButton(_ item: (tab: AppTab, title: LocalizedStringResource, icon: String)) -> some View {
        let isSelected = selection == item.tab
        return Button {
            if isSelected {
                onRetap(item.tab)
            } else {
                // Do not disable descendant animations here: the bar owns its selection
                // spring, while MainTabView suppresses animation on the tab viewport.
                withTransaction(Transaction(animation: nil)) {
                    selection = item.tab
                }
            }
        } label: {
            let labelLayout = dynamicTypeSize.isAccessibilitySize || horizontalSizeClass == .regular ? AnyLayout(HStackLayout(spacing: 8)) : AnyLayout(VStackLayout(spacing: 2))
            labelLayout {
                Image.app(item.icon)
                    .font(.body)
                    .accessibilityHidden(true)
                Text(item.title)
                    .font(.medeo(12, weight: isSelected ? .semibold : .medium, relativeTo: .caption))
            }
            .foregroundStyle(isSelected ? Palette.violetText : Palette.iron)
            .padding(.vertical, 3)
            .frame(minWidth: Metrics.minTapTarget, maxWidth: .infinity, minHeight: Metrics.minTapTarget)
            .background {
                if isSelected {
                    if reduceMotion {
                        Capsule().fill(Palette.paper)
                    } else {
                        Capsule().fill(Palette.paper.opacity(0.85))
                            .matchedGeometryEffect(id: "selected", in: glass)
                    }
                }
            }
            .contentShape(.capsule)
        }
        .buttonStyle(.pressableAction)
        .accessibilityShowsLargeContentViewer { Text(item.title) }
        .accessibilityAddTraits(isSelected ? [.isSelected, .isButton] : .isButton)
    }

    private var plusButton: some View {
        Menu {
            AddMenuItems(onPick: onCapture)
        } label: {
            Image.app("plus")
                .font(.title3.weight(.semibold))
                .foregroundStyle(Palette.inkInverse)
                .symbolEffect(.bounce, options: .nonRepeating, value: saves)
                .symbolEffectsRemoved(reduceMotion)
                .scaleEffect(reduceMotion || entranceSettled ? 1 : 0.88)
                .accessibilityHidden(true)
                .frame(width: 54, height: 54)
                .background(Palette.violetText, in: .circle)
        }
        .accessibilityLabel(Text("Add payment"))
        .menuIndicator(.hidden)
        .menuStyle(.borderlessButton)
        .buttonStyle(.plain)
        // The Add, Say and Snap sheets grow out of the + and shrink back into it.
        .matchedTransitionSource(id: ZoomSource.add, in: zoomNamespace ?? glass)
        // A light tap with the bounce: saved. Light, because saving happens many times a day.
        .haptic(.impact(weight: .light), trigger: saves)
        .accessibilityInputLabels([Text("Add payment"), Text("Add"), Text("Plus")])
    }
}
