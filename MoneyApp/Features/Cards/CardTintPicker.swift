import SwiftUI

struct CardTintPicker: View {
    @Binding var selection: Card.Tint

    var body: some View {
        ScrollView(.horizontal) {
            HStack(spacing: 12) {
                ForEach(Card.Tint.allCases, id: \.self) { tint in
                    Button {
                        withAnimation(.appSnappy) { selection = tint }
                    } label: {
                        Circle()
                            .fill(tint.background)
                            .overlay {
                                Circle().strokeBorder(Palette.ash.opacity(tint == .bone || tint == .ink ? 1 : 0), lineWidth: 1)
                            }
                            .overlay {
                                Image.app("checkmark")
                                    .font(.footnote.bold())
                                    .foregroundStyle(tint.foreground)
                                    .opacity(selection == tint ? 1 : 0)
                                    .scaleEffect(selection == tint ? 1 : 0.95)
                            }
                            .frame(width: Metrics.minTapTarget, height: Metrics.minTapTarget)
                    }
                    .buttonStyle(.pressableAction)
                    .accessibilityLabel(Text(tint.title))
                    .accessibilityAddTraits(selection == tint ? .isSelected : [])
                }
            }
            .padding(.vertical, 4)
        }
        .scrollIndicators(.hidden)
        .haptic(.selection, trigger: selection)
    }
}
