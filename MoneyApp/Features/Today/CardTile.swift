import SwiftUI

struct CardTile: View {
    let card: CardSummary
    @Environment(\.locale) private var locale

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(card.name)
                    .font(.rowTitle)
                    .lineLimit(1)
                Spacer()
                if let lastFour = card.lastFour {
                    Text("•• \(lastFour)")
                        .font(.caption)
                        .opacity(0.7)
                }
            }

            Spacer(minLength: 12)

            Text(card.balance.formatted(locale: locale))
                .font(.medeo(28, weight: .semibold, relativeTo: .title))
                .lineLimit(1)
                .minimumScaleFactor(0.5)
                .contentTransition(.numericText(value: Double(card.balance.minorUnits)))
                .animation(.appSnappy, value: card.balance)

            Text(card.caption ?? String(localized: "Money you have"))
                .font(.caption)
                .opacity(0.7)
        }
        .padding(18)
        .frame(minHeight: 140)
        .foregroundStyle(foreground)
        .background(background, in: .rect(cornerRadius: Metrics.cardRadius))
        .accessibilityElement(children: .combine)
    }

    private var background: Color { card.tint.background }
    private var foreground: Color { card.tint.foreground }
}
