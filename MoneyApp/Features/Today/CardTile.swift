import SwiftUI

struct CardTile: View {
    let card: CardSummary
    @Environment(\.locale) private var locale

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                // Two lines for long names ("Bank of America Everyday"); the balance keeps its line.
                Text(card.name)
                    .font(.rowTitle)
                    .lineLimit(2)
                Spacer()
                if let lastFour = card.lastFour {
                    Text("•• \(lastFour)")
                        .font(.caption)
                }
            }

            Spacer(minLength: 12)

            Text(card.balance.formatted(locale: locale))
                .font(.tileValue)
                .lineLimit(1)
                .minimumScaleFactor(0.5)
                .rollingNumber(card.balance.minorUnits)

            Text(card.caption ?? String(localized: "Money you have"))
                .font(.caption)
        }
        .padding(18)
        .frame(minHeight: 140)
        .foregroundStyle(foreground)
        .background(background, in: .rect(cornerRadius: Metrics.cardRadius))
        .overlay {
            RoundedRectangle(cornerRadius: Metrics.cardRadius)
                .strokeBorder(card.tint.border, lineWidth: 1)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        }
        .accessibilityElement(children: .combine)
    }

    private var background: Color { card.tint.background }
    private var foreground: Color { card.tint.foreground }
}
