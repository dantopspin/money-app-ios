import SwiftUI

/// The typed amount, formatted for the region as you type. Rolls digit by digit
/// and shrinks to fit rather than wrapping or cutting off. While calculating,
/// the sum sits above the live result: "£12 + 4.50" over "£16.50".
struct AmountDisplay: View {
    let input: AmountInput
    let currencyCode: String
    let kind: Payment.Kind
    @Environment(\.locale) private var locale

    var body: some View {
        VStack(spacing: 4) {
            Text(expressionText ?? " ")
                .font(.medeo(20, weight: .medium, relativeTo: .title3))
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .minimumScaleFactor(0.5)
                .opacity(expressionText == nil ? 0 : 1)
                .animation(.appSnappy, value: expressionText)

            Text(resultText)
                .font(.entryAmount)
                .foregroundStyle(input.isEmpty ? Palette.ash : (kind == .moneyIn ? Palette.ok : Palette.ink))
                .lineLimit(1)
                .minimumScaleFactor(0.3)
                .contentTransition(.numericText(value: Double(input.minorUnits)))
                .animation(.appSnappy, value: input.minorUnits)
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text("Amount \(resultText)"))
    }

    /// Shows the fraction only once it matters, so "12" reads as £12 and "12.5" as £12.50.
    private var resultText: String {
        let money = Money(minorUnits: input.minorUnits, currencyCode: currencyCode)
        let showsFraction = input.text.contains(".") || input.isCalculating || input.minorUnits % 100 != 0
        return money.formatted(locale: locale, showsFraction: showsFraction && money.fractionDigits > 0)
    }

    private var expressionText: String? {
        guard let expression = input.pendingExpression else { return nil }
        let lhs = Money(minorUnits: expression.lhs, currencyCode: currencyCode).formatted(locale: locale)
        let operand = input.text.isEmpty ? "" : " \(input.text)"
        return "\(lhs) \(expression.op.symbol)\(operand)"
    }
}
