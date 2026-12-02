import SwiftUI

/// A card in Settings' grid: its colour, name and balance. Tap to edit; drag to reorder.
struct SettingsCardTile: View {
    let card: Card
    let balance: Money
    @Environment(\.locale) private var locale

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(card.name)
                .font(.caption)
                .lineLimit(1)
            Spacer(minLength: 0)
            Text(balance.formatted(locale: locale))
                .font(.rowValue)
                .lineLimit(1)
                .minimumScaleFactor(0.5)
        }
        .padding(.horizontal, 11)
        .padding(.vertical, 10)
        .frame(maxWidth: .infinity, minHeight: 76, alignment: .leading)
        .foregroundStyle(card.tint.foreground)
        .background(card.tint.background, in: .rect(cornerRadius: Metrics.tileRadius))
        .overlay {
            RoundedRectangle(cornerRadius: Metrics.tileRadius)
                .strokeBorder(card.tint.border, lineWidth: 1)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text("\(card.name), balance \(balance.formatted(locale: locale))"))
        .accessibilityHint(Text("Edit card"))
    }
}
