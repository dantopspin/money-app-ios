import SwiftUI

/// Medeo Sans (variable, SIL OFL) for content. System chrome (navigation titles,
/// tab bar, toolbars, alerts) stays in SF so it matches the rest of iOS.
///
/// Every size is tied to a text style so it scales with Dynamic Type.
/// Medeo has no tabular figures, so amounts animate with `.numericText`
/// instead of relying on fixed-width digits.
extension Font {
    static func medeo(
        _ size: Double,
        weight: Font.Weight = .regular,
        relativeTo style: Font.TextStyle = .body
    ) -> Font {
        .custom("Medeo Sans", size: size, relativeTo: style).weight(weight)
    }

    /// The big number inside the Today ring. Shrinks to fit via `minimumScaleFactor`.
    static let heroAmount = medeo(76, weight: .semibold, relativeTo: .largeTitle)
    /// The amount on the Add sheet and the onboarding result.
    static let entryAmount = medeo(64, weight: .semibold, relativeTo: .largeTitle)
    /// The main figure on a secondary screen: Plan, Debts, Net worth, a chart period.
    static let screenValue = medeo(40, weight: .semibold, relativeTo: .largeTitle)
    /// A figure inside a card or tile: card balance, forecast, insight.
    static let tileValue = medeo(28, weight: .semibold, relativeTo: .title)
    /// The one headline on a full-bleed onboarding screen (Welcome, Pro).
    static let displayTitle = medeo(34, weight: .semibold, relativeTo: .largeTitle)
    static let sectionTitle = medeo(20, weight: .semibold, relativeTo: .title3)
    static let rowTitle = medeo(17, weight: .medium, relativeTo: .body)
    static let rowValue = medeo(17, weight: .semibold, relativeTo: .body)
    static let rowDetail = medeo(15, relativeTo: .subheadline)
    static let caption = medeo(13, weight: .medium, relativeTo: .footnote)
    static let buttonLabel = medeo(17, weight: .semibold, relativeTo: .headline)
    static let questionTitle = medeo(30, weight: .semibold, relativeTo: .largeTitle)
    /// The big mic and other hero SF Symbols. Scales with Dynamic Type.
    static let heroSymbol = Font.system(.largeTitle, weight: .semibold)
}


/// One Text keeps the amount on a single baseline and preserves numeric transitions.
/// Financial precision is unchanged. The caller supplies its tested contrast pair.
enum BalanceTypography {
    static func text(_ money: Money, locale: Locale, primary: Color, secondary: Color,
                     increasedContrast: Bool = false, showsFraction: Bool = true) -> Text {
        var result = AttributedString()
        for part in money.balanceParts(locale: locale, showsFraction: showsFraction) {
            var run = AttributedString(part.text)
            run.foregroundColor = part.subordinate && !increasedContrast ? secondary : primary
            result.append(run)
        }
        return Text(result)
    }
}
