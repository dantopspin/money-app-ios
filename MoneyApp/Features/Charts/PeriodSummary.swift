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
                .foregroundStyle(.secondary)
            Text(Money(minorUnits: model.totalSpent, currencyCode: currencyCode).formatted(locale: locale))
                .font(.medeo(36, weight: .semibold, relativeTo: .largeTitle))
                .lineLimit(1)
                .minimumScaleFactor(0.5)
                .contentTransition(.numericText(value: Double(model.totalSpent)))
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
        if model.offset == 0 { return String(localized: "This period so far") }
        let last = Calendar.current.date(byAdding: .day, value: -1, to: model.interval.end) ?? model.interval.end
        return (model.interval.start..<last).formatted(.interval.day().month())
    }

    /// Only once both periods have real data, so "100% more" never shows after one payment.
    private var comparison: (text: String, isLess: Bool)? {
        guard model.hasEnoughForInsights, let previous = model.previousTotalSpent, previous > 0 else { return nil }
        let change = Double(model.totalSpent - previous) / Double(previous)
        let percent = abs(change).formatted(.percent.precision(.fractionLength(0)))
        return change < 0
            ? (String(localized: "\(percent) less than the period before"), true)
            : (String(localized: "\(percent) more than the period before"), false)
    }
}
