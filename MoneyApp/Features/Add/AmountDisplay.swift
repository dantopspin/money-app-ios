import SwiftUI

/// The typed amount, formatted for the region as you type. Rolls digit by digit
/// and shrinks to fit rather than wrapping or cutting off.
struct AmountDisplay: View {
    let input: AmountInput
    let currencyCode: String
    let kind: Payment.Kind
    @Environment(\.locale) private var locale

    var body: some View {
        Text(text)
            .font(.entryAmount)
            .foregroundStyle(input.isEmpty ? Palette.ash : (kind == .moneyIn ? Palette.ok : Palette.ink))
            .lineLimit(1)
            .minimumScaleFactor(0.3)
            .contentTransition(.numericText(value: Double(input.minorUnits)))
            .animation(.appSnappy, value: input.minorUnits)
            .frame(maxWidth: .infinity)
            .accessibilityLabel(Text("Amount \(text)"))
    }

    /// Shows the fraction only once the person has typed the decimal point,
    /// so "12" reads as £12 and "12.5" as £12.50.
    private var text: String {
        let money = Money(minorUnits: input.minorUnits, currencyCode: currencyCode)
        return money.formatted(locale: locale, showsFraction: input.text.contains("."))
    }
}
