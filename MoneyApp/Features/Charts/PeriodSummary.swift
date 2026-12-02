import SwiftUI

/// "12 Nov – 11 Dec · Spent £1,060 · 8% less than the period before".
struct PeriodSummary: View {
    let model: ChartsModel
    let currencyCode: String
    @Environment(\.locale) private var locale

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(periodTitle)
                .font(.rowDetail)
                .foregroundStyle(Palette.iron)
            Text(Money(minorUnits: model.totalSpent, currencyCode: currencyCode).formatted(locale: locale))
                .font(.screenValue)
                .tracking(-0.5)
                .lineLimit(1)
                .minimumScaleFactor(0.5)
                .rollingNumber(model.totalSpent, animated: false)
            if let comparison {
                Label(comparison.text, systemImage: comparison.isLess ? "arrow.down.right" : "arrow.up.right")
                    .font(.rowDetail)
                    .foregroundStyle(comparison.isLess ? Palette.ok : Palette.careText)
            }
        }
        .padding(.vertical, 6)
        .accessibilityElement(children: .combine)
    }

    private var periodTitle: String {
        if let range = model.customRange {
            return range.formatted(calendar: model.calendar, now: model.now, locale: locale)
        }
        return Self.periodTitle(interval: model.interval, offset: model.offset, calendar: model.calendar)
    }

    static func periodTitle(interval: DateInterval, offset: Int, calendar: Calendar) -> String {
        if offset == 0 { return String(localized: "This period so far") }
        let last = calendar.date(byAdding: .day, value: -1, to: interval.end) ?? interval.end
        guard last > interval.start else { return interval.start.formatted(.dateTime.day().month()) }
        return (interval.start..<last).formatted(.interval.day().month())
    }

    /// Only once both periods have real data, so "100% more" never shows after one payment.
    private var comparison: (text: String, isLess: Bool)? {
        guard model.hasEnoughForInsights, let change = model.comparisonChange else { return nil }
        let percent = abs(change).formatted(.percent.precision(.fractionLength(0)))
        return change < 0
            ? (String(localized: "\(percent) less over the same days"), true)
            : (String(localized: "\(percent) more over the same days"), false)
    }
}
