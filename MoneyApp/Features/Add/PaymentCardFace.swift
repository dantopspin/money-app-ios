import SwiftUI

/// One card in the Add carousel. "The card is the form": the picked card shows
/// the amount you're typing and what its balance will be after this payment.
/// The other cards show their balance, dimmed, so you can see where money is.
struct PaymentCardFace: View {
    let card: Card
    let balance: Money
    let input: AmountInput
    let kind: Payment.Kind
    let isSelected: Bool
    @Environment(\.locale) private var locale
    @Environment(\.colorSchemeContrast) private var contrast

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .firstTextBaseline) {
                Text(card.name)
                    .font(.rowTitle)
                    .lineLimit(1)
                Spacer(minLength: 8)
                Text(card.currencyCode)
                    .font(.caption)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(foreground.opacity(0.12), in: .rect(cornerRadius: Metrics.chipRadius))
            }

            Spacer(minLength: 12)

            if isSelected {
                amount
            } else {
                BalanceTypography.text(balance, locale: locale, primary: card.tint.foreground,
                                       secondary: card.tint.secondaryForeground, increasedContrast: contrast == .increased)
                    .font(.tileValue)
                    .lineLimit(1)
                    .minimumScaleFactor(0.5)
            }

            Spacer(minLength: 12)

            footer
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 18)
        .frame(maxWidth: .infinity, minHeight: 196, alignment: .leading)
        .foregroundStyle(foreground)
        .modifier(CardSurfaceStyle(tint: card.tint))
        .opacity(isSelected ? 1 : 0.72)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text("\(card.name), balance \(balance.formatted(locale: locale))"))
        .accessibilityValue(isSelected ? Text(spokenValue) : Text(""))
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    private var spokenValue: String {
        var parts = [AppLanguage.localized("Amount: \(amountText)", locale: locale)]
        if let expression = AmountDisplay.expressionText(input, currencyCode: card.currencyCode, locale: locale) {
            parts.append(expression)
        }
        if !input.isEmpty {
            let afterText = after.formatted(locale: locale)
            if isShort {
                parts.append(AppLanguage.localized("Not enough, balance after \(afterText)", locale: locale))
            } else {
                parts.append(AppLanguage.localized("After this \(afterText)", locale: locale))
            }
        }
        return parts.joined(separator: ". ")
    }

    private var amount: some View {
        VStack(alignment: .leading, spacing: 2) {
            if let expression = AmountDisplay.expressionText(input, currencyCode: card.currencyCode, locale: locale) {
                Text(expression)
                    .font(.medeo(20, weight: .medium, relativeTo: .title3))
                    .foregroundStyle(card.tint.secondaryForeground(increasedContrast: contrast == .increased))
                    .lineLimit(1)
                    .minimumScaleFactor(0.5)
            }
            Text(amountText)
                .font(.entryAmount)
                .tracking(-1.0)
                .opacity(input.isEmpty ? 0.55 : 1)
                .lineLimit(1)
                .minimumScaleFactor(0.4)
                // Typed by you, many times a day: instant, no roll.
                .rollingNumber(input.minorUnits, animated: false)
        }
    }

    @ViewBuilder
    private var footer: some View {
        VStack(alignment: .leading, spacing: 4) {
            if isSelected && !input.isEmpty {
                if isShort {
                    Text("Not enough · \(after.formatted(locale: locale))")
                        .font(.medeo(15, weight: .semibold, relativeTo: .subheadline))
                        .foregroundStyle(Palette.careText)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(Palette.paper, in: .rect(cornerRadius: Metrics.chipRadius))
                } else {
                    Text("After this \(after.formatted(locale: locale))")
                        .font(.rowDetail)
                }
                Text(balance.formatted(locale: locale))
                    .font(.rowDetail)
                    .foregroundStyle(card.tint.secondaryForeground(increasedContrast: contrast == .increased))
            } else if isSelected {
                // Nothing typed yet, so the big figure is the amount being
                // entered, not the balance. The word on its own captioned a
                // number that wasn't there, and read as a balance of zero.
                Text("Balance \(balance.formatted(locale: locale))")
                    .font(.rowDetail)
                    .foregroundStyle(card.tint.secondaryForeground(increasedContrast: contrast == .increased))
            } else {
                Text("Balance")
                    .font(.rowDetail)
                    .foregroundStyle(card.tint.secondaryForeground(increasedContrast: contrast == .increased))
            }
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    private var amountText: String {
        let text = AmountDisplay.resultText(input, currencyCode: card.currencyCode, locale: locale)
        return kind == .moneyIn && !input.isEmpty ? "+\(text)" : text
    }

    private var typed: Money {
        Money(minorUnits: input.minorUnits, currencyCode: card.currencyCode)
    }

    /// The balance once this payment is saved.
    private var after: Money {
        kind == .moneyIn ? balance + typed : balance - typed
    }

    /// Spending more than the card holds. Shown, never blocked: cash runs out, cards go overdrawn.
    private var isShort: Bool {
        kind != .moneyIn && after.isNegative
    }

    private var foreground: Color { card.tint.foreground }
}
