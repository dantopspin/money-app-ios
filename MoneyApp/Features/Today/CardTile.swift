import SwiftUI

struct CardTile: View {
    let card: CardSummary
    @Environment(\.locale) private var locale
    @Environment(\.colorSchemeContrast) private var contrast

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

            BalanceTypography.text(card.balance, locale: locale, primary: card.tint.foreground,
                                   secondary: card.tint.secondaryForeground, increasedContrast: contrast == .increased)
                .font(.tileValue)
                .lineLimit(1)
                .minimumScaleFactor(0.5)
                .rollingNumber(card.balance.minorUnits)
                .accessibilityLabel(Text(card.balance.formatted(locale: locale)))

            Text(card.caption ?? AppLanguage.localized("Money you have", locale: locale))
                .font(.caption)
        }
        .padding(18)
        .frame(minHeight: 140)
        .foregroundStyle(foreground)
        .modifier(CardSurfaceStyle(tint: card.tint))
        .accessibilityElement(children: .combine)
    }

    private var foreground: Color { card.tint.foreground }
}
