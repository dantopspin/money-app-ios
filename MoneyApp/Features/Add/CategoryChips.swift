import SwiftUI

/// "What for" chips. Horizontal scroll that runs edge to edge.
struct CategoryChips: View {
    @Binding var selection: SpendCategory

    var body: some View {
        ScrollView(.horizontal) {
            HStack(spacing: 8) {
                ForEach(SpendCategory.spending) { category in
                    Button {
                        selection = category
                    } label: {
                        // 36 pt pill (19.5 pt line + 8.25 pt above and below), 44 pt tap area.
                        PillLabel(category.title, systemImage: category.systemImage, vertical: 8.25)
                            .foregroundStyle(selection == category ? Palette.inkInverse : Palette.ink)
                            .background(selection == category ? Palette.ink : Palette.bone, in: .capsule)
                            .frame(minHeight: Metrics.minTapTarget)
                            .contentShape(.rect)
                    }
                    .buttonStyle(.pressable)
                    .accessibilityAddTraits(selection == category ? .isSelected : [])
                }
            }
            .padding(.vertical, 4)
        }
        .scrollIndicators(.hidden)
        .contentMargins(.horizontal, 16, for: .scrollContent)
        .padding(.horizontal, -16)
        .haptic(.selection, trigger: selection)
    }
}
