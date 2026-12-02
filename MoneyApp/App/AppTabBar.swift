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
    let onPick: @MainActor (CaptureMode) -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Namespace private var glass
    @Environment(\.zoomNamespace) private var zoomNamespace

    private let tabs: [(tab: AppTab, title: LocalizedStringResource, icon: String)] = [
        (.today, "Today", "circle"),
        (.history, "History", "list.bullet"),
        (.plan, "Plan", "calendar"),
    ]

    var body: some View {
        GlassEffectContainer(spacing: 16) {
            HStack(alignment: .bottom, spacing: 14) {
                HStack(spacing: 2) {
                    ForEach(tabs, id: \.tab) { item in
                        tabButton(item)
                    }
                }
                .padding(4)
                .frame(maxWidth: .infinity)
                .frame(minHeight: 62)
                .glassEffect(.regular, in: .capsule)

                // The menu hangs above the + as an overlay, so the tab pill keeps its size.
                plusButton
                    .overlay(alignment: .bottomTrailing) {
                        // No view transition of our own: inside the container the menu's glass
                        // morphs out of the + and back into it (Apple's "Applying Liquid Glass to
                        // custom views" pattern); a scale on top would fight that morph.
                        if isAddMenuOpen {
                            AddMenuItems(glass: glass) { mode in
                                isAddMenuOpen = false
                                onPick(mode)
                            }
                            .fixedSize()
                            .padding(.bottom, 62 + 12)
                        }
                    }
            }
        }
        .containerHorizontalMargins()
        .padding(.bottom, 4)
        .animation(.appMorph, value: isAddMenuOpen)
        .animation(.appSnappy, value: selection)
    }

    private func tabButton(_ item: (tab: AppTab, title: LocalizedStringResource, icon: String)) -> some View {
        let isSelected = selection == item.tab
        return Button {
            selection = item.tab
            isAddMenuOpen = false
        } label: {
            VStack(spacing: 2) {
                Image.app(item.icon)
                    .font(.title3)
                Text(item.title)
                    .font(.medeo(12, weight: isSelected ? .semibold : .medium, relativeTo: .caption))
            }
            .foregroundStyle(isSelected ? Palette.violetText : Palette.iron)
            .padding(.vertical, 4)
            .frame(maxWidth: .infinity, minHeight: Metrics.minTapTarget)
            .background {
                if isSelected {
                    Capsule()
                        .fill(Palette.paper.opacity(0.85))
                        .matchedGeometryEffect(id: "selected", in: glass)
                }
            }
            .contentShape(.capsule)
        }
        .buttonStyle(.pressable)
        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
        .accessibilityShowsLargeContentViewer { Text(item.title) }
        .accessibilityAddTraits(isSelected ? [.isSelected, .isButton] : .isButton)
        .haptic(.selection, trigger: isSelected)
    }

    private var plusButton: some View {
        Button {
            isAddMenuOpen.toggle()
        } label: {
            Image.app("plus")
                .font(.title2.weight(.semibold))
                .foregroundStyle(Palette.inkInverse)
                .symbolEffect(.bounce, options: .nonRepeating, value: saves)
                .symbolEffectsRemoved(reduceMotion)
                .rotationEffect(.degrees(isAddMenuOpen ? 45 : 0))
                .frame(width: 62, height: 62)
                .glassEffect(.regular.tint(isAddMenuOpen ? Palette.ink : Palette.violetText).interactive(), in: .circle)
                .glassEffectID("plus", in: glass)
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
