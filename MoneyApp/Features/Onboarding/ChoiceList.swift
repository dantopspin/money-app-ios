import SwiftUI

/// Big full-width tiles: symbol + words. Selected tiles fill lavender with a violet edge.
struct ChoiceList<Option: ChoiceOption>: View {
    let options: Option.AllCases
    let isSelected: @MainActor (Option) -> Bool
    let toggle: @MainActor (Option) -> Void
    @State private var tapCount = 0

    var body: some View {
        VStack(spacing: 10) {
            ForEach(options) { option in
                ChoiceTile(title: option.title, systemImage: option.systemImage, isSelected: isSelected(option)) {
                    withAnimation(.appSnappy) { toggle(option) }
                    tapCount += 1
                }
            }
        }
        .sensoryFeedback(.selection, trigger: tapCount)
    }
}

struct ChoiceTile: View {
    let title: LocalizedStringResource
    let systemImage: String
    let isSelected: Bool
    let action: @MainActor () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 14) {
                Image(systemName: systemImage)
                    .font(.title3)
                    .foregroundStyle(isSelected ? Palette.violetText : Palette.iron)
                    .frame(width: 28)
                Text(title)
                    .font(.rowTitle)
                    .foregroundStyle(Palette.ink)
                    .multilineTextAlignment(.leading)
                Spacer(minLength: 8)
                Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                    .font(.title3)
                    .foregroundStyle(isSelected ? Palette.violetText : Palette.ash)
                    .contentTransition(.symbolEffect(.replace))
            }
            .padding(.horizontal, 16)
            .frame(maxWidth: .infinity, minHeight: 60)
            .background(isSelected ? Palette.lavender : Palette.bone, in: .rect(cornerRadius: Metrics.tileRadius))
            .overlay {
                RoundedRectangle(cornerRadius: Metrics.tileRadius)
                    .strokeBorder(isSelected ? Palette.violetLine : .clear, lineWidth: 1.5)
            }
            .contentShape(.rect(cornerRadius: Metrics.tileRadius))
        }
        .buttonStyle(.pressable)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}
