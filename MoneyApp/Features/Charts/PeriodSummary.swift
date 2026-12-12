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
            if let utilization = model.utilization {
                utilizationBar(utilization)
            }
            if model.unvaluedCount > 0 {
                Text("Some foreign-currency amounts are waiting for rates. Totals are partial.")
                    .font(.caption)
                    .foregroundStyle(Palette.iron)
            }
            if let pace = model.paceRemaining {
                let amount = money(pace >= 0 ? pace : 0.subtractingClamped(pace))
                Text(pace >= 0 ? "At this pace, \(amount) left by payday" : "At this pace, \(amount) over before payday")
                    .font(.caption)
                    .foregroundStyle(Palette.iron)
            }
            if let comparison {
                Label(comparison.text, systemImage: comparison.isLess ? "arrow.down.right" : "arrow.up.right")
                    .font(.rowDetail)
                    .foregroundStyle(comparison.isLess ? Palette.ok : Palette.careText)
            }
        }
        .padding(.vertical, 6)
        .accessibilityElement(children: .combine)
    }

    private func money(_ units: Int) -> String {
        Money(minorUnits: units, currencyCode: currencyCode).formatted(locale: locale)
    }

    private func utilizationBar(_ value: ChartsModel.CycleUtilization) -> some View {
        let parts: [(Int, Color)] = [(value.spent, Palette.violet), (value.reserved, Palette.iron), (value.remaining, Palette.lavender)]
        let total = parts.reduce(0.0) { $0 + Double($1.0) }
        return VStack(alignment: .leading, spacing: 6) {
            GeometryReader { proxy in
                HStack(spacing: 0) {
                    ForEach(parts.indices, id: \.self) { index in
                        Rectangle().fill(parts[index].1)
                            .frame(width: total > 0 ? proxy.size.width * CGFloat(Double(parts[index].0) / total) : 0)
                    }
                }
                .clipShape(.capsule)
            }
            .frame(height: 8)
            .accessibilityHidden(true)
            ViewThatFits(in: .horizontal) {
                HStack {
                    Text("Spent \(money(value.spent))")
                    if value.reserved > 0 { Text("Reserved \(money(value.reserved))") }
                    Text(value.overBy > 0 ? "Over by \(money(value.overBy))" : "Free left \(money(value.remaining))")
                        .foregroundStyle(value.overBy > 0 ? Palette.over : Palette.ink)
                }
                VStack(alignment: .leading, spacing: 4) {
                    Text("Spent \(money(value.spent))")
                    if value.reserved > 0 { Text("Reserved \(money(value.reserved))") }
                    Text(value.overBy > 0 ? "Over by \(money(value.overBy))" : "Free left \(money(value.remaining))")
                        .foregroundStyle(value.overBy > 0 ? Palette.over : Palette.ink)
                }
            }
            .font(.caption)
            Text("Full cycle · not today's spending allowance")
                .font(.caption)
                .foregroundStyle(Palette.iron)
        }
    }

    private var periodTitle: String {
        if let range = model.customRange {
            return range.formatted(calendar: model.calendar, now: model.now, locale: locale)
        }
        return Self.periodTitle(interval: model.interval, offset: model.offset, calendar: model.calendar, now: model.now, locale: locale)
    }

    static func periodTitle(
        interval: DateInterval,
        offset: Int,
        calendar: Calendar,
        now: Date = .now,
        locale: Locale = .current
    ) -> String {
        if offset == 0 { return AppLanguage.localized("This period so far", locale: locale) }
        let last = calendar.date(byAdding: .day, value: -1, to: interval.end) ?? interval.end
        let sameYear = calendar.isDate(interval.start, equalTo: now, toGranularity: .year)
            && calendar.isDate(last, equalTo: now, toGranularity: .year)
        if last <= interval.start {
            return sameYear
                ? interval.start.formatted(.dateTime.day().month().locale(locale))
                : interval.start.formatted(.dateTime.day().month().year().locale(locale))
        }
        return sameYear
            ? (interval.start..<last).formatted(.interval.day().month().locale(locale))
            : (interval.start..<last).formatted(.interval.day().month().year().locale(locale))
    }

    /// Only once both periods have real data, so "100% more" never shows after one payment.
    private var comparison: (text: String, isLess: Bool)? {
        guard model.hasEnoughForInsights, let change = model.comparisonChange else { return nil }
        let percent = abs(change).formatted(.percent.precision(.fractionLength(0)))
        return change < 0
            ? (AppLanguage.localized("\(percent) less over the same days", locale: locale), true)
            : (AppLanguage.localized("\(percent) more over the same days", locale: locale), false)
    }
}
