import SwiftUI

/// The bottom bar from the design boards: a glass pill with Today, History and Plan,
/// and beside it a separate violet + that the Add menu grows up out of.
/// The system tab bar is hidden; TabView still holds each tab's state.
struct AppTabBar: View {
    @Binding var selection: AppTab
    @Binding var isAddMenuOpen: Bool
    let onPick: @MainActor (CaptureMode) -> Void
    @Namespace private var glass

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
                .frame(height: 62)
                .glassEffect(.regular, in: .capsule)

                // The menu hangs above the + as an overlay, so the tab pill keeps its size.
                plusButton
                    .overlay(alignment: .bottomTrailing) {
                        if isAddMenuOpen {
                            AddMenuItems { mode in
                                isAddMenuOpen = false
                                onPick(mode)
                            }
                            .fixedSize()
                            .padding(.bottom, 62 + 12)
                            .padding(.trailing, 0)
                            .transition(.scale(scale: 0.3, anchor: .bottomTrailing).combined(with: .opacity))
                        }
                    }
            }
        }
        .padding(.horizontal, 16)
        .padding(.bottom, 4)
        .animation(.appSnappy, value: isAddMenuOpen)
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
            .frame(maxWidth: .infinity, maxHeight: .infinity)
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
                .rotationEffect(.degrees(isAddMenuOpen ? 45 : 0))
                .frame(width: 62, height: 62)
                .glassEffect(.regular.tint(isAddMenuOpen ? Palette.ink : Palette.violetText).interactive(), in: .circle)
        }
        .buttonStyle(.pressable)
        .accessibilityLabel(isAddMenuOpen ? Text("Close") : Text("Add payment"))
        .accessibilityInputLabels([Text("Add payment"), Text("Add"), Text("Plus")])
    }
}
