import SwiftUI

/// The bottom bar from the design boards: a glass pill with Today, History and Plan,
/// and beside it a separate violet + that the Add menu grows up out of.
/// The system tab bar is hidden; TabView still holds each tab's state.
struct AppTabBar: View {
    @Binding var selection: AppTab
    @Binding var isAddMenuOpen: Bool
    /// Counts new payments saved. The + bounces as the Add sheet lands back in it:
    /// the save went where the sheet came from.
    var saves = 0
    var entranceSettled = true
    let onPick: @MainActor (CaptureMode) -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Namespace private var glass
    @Environment(\.zoomNamespace) private var zoomNamespace

    private let tabs: [(tab: AppTab, title: LocalizedStringResource, icon: String)] = [
        (.today, "Today", "circle"),
        (.history, "History", "list.bullet"),
        (.plan, "Plan", "calendar"),
    ]

    var body: some View {
        GlassEffectContainer(spacing: 16) {
            let stacked = dynamicTypeSize.isAccessibilitySize || horizontalSizeClass == .regular
            let layout = stacked ? AnyLayout(VStackLayout(alignment: .trailing, spacing: 8)) : AnyLayout(HStackLayout(alignment: .bottom, spacing: 14))
            layout {
                let tabLayout = stacked ? AnyLayout(VStackLayout(spacing: 2)) : AnyLayout(HStackLayout(spacing: 2))
                tabLayout {
                    ForEach(tabs, id: \.tab) { item in
                        tabButton(item)
                    }
                }
                .padding(4)
                .frame(maxWidth: .infinity)
                .frame(minHeight: 62)
                .koppiFunctionalSurface()

                // The menu hangs above the + as an overlay, so the tab pill keeps its size.
                plusButton
                    .overlay(alignment: .bottomTrailing) {
                        // The solid close button is not a glass morph source. The menu
                        // owns its translucent material independently.
                        if isAddMenuOpen {
                            AddMenuItems(glass: glass) { mode in
                                isAddMenuOpen = false
                                onPick(mode)
                            }
                            .fixedSize(horizontal: false, vertical: true)
                            .padding(.bottom, 62 + 12)
                            .transition(reduceMotion ? .opacity : .offset(y: 8).combined(with: .opacity))
                        }
                    }
            }
        }
        .containerHorizontalMargins()
        .animation(reduceMotion ? nil : .appMorph, value: isAddMenuOpen)
        .animation(reduceMotion ? nil : .appSnappy, value: selection)
    }

    private func tabButton(_ item: (tab: AppTab, title: LocalizedStringResource, icon: String)) -> some View {
        let isSelected = selection == item.tab
        return Button {
            selection = item.tab
            isAddMenuOpen = false
        } label: {
            let labelLayout = dynamicTypeSize.isAccessibilitySize || horizontalSizeClass == .regular ? AnyLayout(HStackLayout(spacing: 8)) : AnyLayout(VStackLayout(spacing: 2))
            labelLayout {
                Image.app(item.icon)
                    .font(.title3)
                    .accessibilityHidden(true)
                Text(item.title)
                    .font(.medeo(12, weight: isSelected ? .semibold : .medium, relativeTo: .caption))
            }
            .foregroundStyle(isSelected ? Palette.violetText : Palette.iron)
            .padding(.vertical, 4)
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
        .buttonStyle(.pressable)
        .accessibilityShowsLargeContentViewer { Text(item.title) }
        .accessibilityAddTraits(isSelected ? [.isSelected, .isButton] : .isButton)
    }

    private var plusButton: some View {
        Button {
            isAddMenuOpen.toggle()
        } label: {
            Image.app("plus")
                .font(.title2.weight(.semibold))
                .foregroundStyle(Palette.inkInverse)
                .accessibilityLabel(isAddMenuOpen ? Text("Close") : Text("Add payment"))
                .symbolEffect(.bounce, options: .nonRepeating, value: saves)
                .symbolEffectsRemoved(reduceMotion)
                .scaleEffect(reduceMotion || entranceSettled ? 1 : 0.88)
                .rotationEffect(.degrees(isAddMenuOpen && !reduceMotion ? 45 : 0))
                .opacity(reduceMotion && isAddMenuOpen ? 0 : 1)
                .accessibilityHidden(true)
                .overlay {
                    if reduceMotion && isAddMenuOpen {
                        Image.app("xmark")
                            .font(.title2.weight(.semibold))
                            .foregroundStyle(Palette.inkInverse)
                            .accessibilityHidden(true)
                    }
                }
                .frame(width: 62, height: 62)
                .background(isAddMenuOpen ? Palette.ink : Palette.violetText, in: .circle)
        }
        .buttonStyle(.pressable)
        // The Add, Say and Snap sheets grow out of the + and shrink back into it.
        .matchedTransitionSource(id: ZoomSource.add, in: zoomNamespace ?? glass)
        // A light tap with the bounce: saved. Light, because saving happens many times a day.
        .haptic(.impact(weight: .light), trigger: saves)
        .accessibilityLabel(isAddMenuOpen ? Text("Close") : Text("Add payment"))
        .accessibilityInputLabels([Text("Add payment"), Text("Add"), Text("Plus")])
    }
}
