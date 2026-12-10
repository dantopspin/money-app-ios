import SwiftUI

/// A card in Settings' grid: its colour, name and balance. Tap to edit; drag to reorder.
struct SettingsCardTile: View {
    let card: Card
    let balance: Money
    @AppStorage("today.maskBalances") private var maskBalances = false
    @Environment(\.locale) private var locale
    @Environment(\.colorSchemeContrast) private var contrast

    private var tileShape: RoundedRectangle {
        RoundedRectangle(cornerRadius: Metrics.tileRadius, style: .continuous)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(card.name)
                .font(.caption)
                .lineLimit(1)
            Spacer(minLength: 0)
            Group {
                if maskBalances {
                    Text("••••••")
                } else {
                    BalanceTypography.text(balance, locale: locale, primary: card.tint.foreground,
                                           secondary: card.tint.secondaryForeground, increasedContrast: contrast == .increased)
                }
            }
                .font(.rowValue)
                .lineLimit(1)
                .minimumScaleFactor(0.5)
        }
        .padding(.horizontal, 11)
        .padding(.vertical, 10)
        .frame(maxWidth: .infinity, minHeight: 76, alignment: .leading)
        .foregroundStyle(card.tint.foreground)
        .modifier(CardSurfaceStyle(tint: card.tint, radius: Metrics.tileRadius))
        .contentShape(tileShape)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(maskBalances ? Text("\(card.name), \(AppLanguage.localized("Hidden", locale: locale))") : Text("\(card.name), balance \(balance.formatted(locale: locale))"))
        .accessibilityHint(Text("Edit card"))
    }
}
