import SwiftUI

/// "What for" chips. Horizontal scroll that runs edge to edge.
struct CategoryChips: View {
    @Binding var selection: SpendCategory

    var body: some View {
        ScrollView(.horizontal) {
            HStack(spacing: 8) {
                ForEach(SpendCategory.spending) { category in
                    Button {
                        withAnimation(.appSnappy) { selection = category }
                    } label: {
                        Label(category.title, systemImage: category.systemImage)
                            .font(.medeo(15, weight: .medium, relativeTo: .subheadline))
                            .padding(.horizontal, 14)
                            .frame(minHeight: 36)
                            .foregroundStyle(selection == category ? Palette.inkInverse : Palette.ink)
                            .background(selection == category ? Palette.ink : Palette.bone, in: .capsule)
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
        .sensoryFeedback(.selection, trigger: selection)
    }
}
