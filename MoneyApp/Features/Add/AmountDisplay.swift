import SwiftUI

/// The typed amount, formatted for the region as you type. Rolls digit by digit
/// and shrinks to fit rather than wrapping or cutting off. While calculating,
/// the sum sits above the live result: "£12 + 4.50" over "£16.50".
struct AmountDisplay: View {
    let input: AmountInput
    let currencyCode: String
    let kind: Payment.Kind
    @Environment(\.locale) private var locale
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(spacing: 4) {
            Text(expressionText ?? " ")
                .font(.medeo(20, weight: .medium, relativeTo: .title3))
                .foregroundStyle(Palette.iron)
                .lineLimit(1)
                .minimumScaleFactor(0.5)
                .opacity(expressionText == nil ? 0 : 1)
                .offset(y: expressionText == nil && !reduceMotion ? 4 : 0)
                .animation(reduceMotion ? nil : .appSmooth, value: expressionText)

            Text(resultText)
                .font(.entryAmount)
                .foregroundStyle(input.isEmpty ? Palette.ash : (kind == .moneyIn ? Palette.ok : Palette.ink))
                .lineLimit(1)
                .minimumScaleFactor(0.5)
                .rollingNumber(input.minorUnits)
                .animation(reduceMotion ? nil : .appSmooth, value: showsFraction)
                .animation(reduceMotion ? nil : .appSmooth, value: input.isEmpty)
                .animation(reduceMotion ? nil : .appSmooth, value: kind)
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text("Amount \(resultText)"))
    }

    private var showsFraction: Bool {
        Self.showsFraction(input, money: Money(minorUnits: input.minorUnits, currencyCode: currencyCode))
    }

    private static func showsFraction(_ input: AmountInput, money: Money) -> Bool {
        guard money.fractionDigits > 0 else { return false }
        let minorScale = (0..<money.fractionDigits).reduce(1) { scale, _ in scale * 10 }
        return input.text.contains(".") || input.isCalculating || input.minorUnits % minorScale != 0
    }

    private var resultText: String {
        Self.resultText(input, currencyCode: currencyCode, locale: locale)
    }

    private var expressionText: String? {
        Self.expressionText(input, currencyCode: currencyCode, locale: locale)
    }

    /// Shows the fraction only once it matters, so "12" reads as £12 and "12.5" as £12.50.
    static func resultText(_ input: AmountInput, currencyCode: String, locale: Locale) -> String {
        let money = Money(minorUnits: input.minorUnits, currencyCode: currencyCode)
        return money.formatted(locale: locale, showsFraction: showsFraction(input, money: money))
    }

    /// "£12 + 4.50" while a sum is being typed, nil otherwise.
    static func expressionText(_ input: AmountInput, currencyCode: String, locale: Locale) -> String? {
        guard let expression = input.pendingExpression else { return nil }
        let lhs = Money(minorUnits: expression.lhs, currencyCode: currencyCode).formatted(locale: locale)
        let operand = input.text.isEmpty ? "" : " \(input.text)"
        return "\(lhs) \(expression.op.symbol)\(operand)"
    }
}
