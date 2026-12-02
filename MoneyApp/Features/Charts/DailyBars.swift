import Charts
import SwiftUI

/// Everyday spending per day, with today's daily number as a reference line.
struct DailyBars: View {
    let days: [ChartsModel.DayTotal]
    let dailyAllowance: Int
    let currencyCode: String
    var referenceLabel: LocalizedStringResource = "Daily number"
    @Environment(\.locale) private var locale
    @Environment(\.accessibilityDifferentiateWithoutColor) private var withoutColor
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// How many stagger groups have grown from the baseline; nil until the first rise
    /// starts. Kept for the view's life, so a period change doesn't play it again.
    @State private var risenGroups: Int?

    var body: some View {
        Chart {
            ForEach(Array(days.enumerated()), id: \.element.id) { index, day in
                BarMark(
                    x: .value("Day", day.day, unit: .day),
                    y: .value("Spent", major(hasRisen(index) ? day.total : 0))
                )
                .foregroundStyle(barFill(isOver: day.total > dailyAllowance))
                .cornerRadius(Metrics.chartMarkRadius)
                .accessibilityLabel(Text(day.day, format: .dateTime.weekday(.wide).day().month()))
                .accessibilityValue(Text(day.total > dailyAllowance
                    ? "\(money(day.total)), over \(String(localized: referenceLabel))"
                    : "\(money(day.total))"))
            }
            RuleMark(y: .value(String(localized: referenceLabel), major(dailyAllowance)))
                .foregroundStyle(Palette.iron)
                .lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 4]))
                .annotation(position: .top, alignment: .leading) {
                    Text(referenceLabel)
                        .font(.caption)
                        .foregroundStyle(Palette.iron)
                }
            // Invisible, at the tallest bar: the scale is the finished chart's from the
            // first frame, so the axis and the reference line don't move while bars grow.
            RuleMark(y: .value("Scale", major(days.map(\.total).max() ?? 0)))
                .opacity(0)
                .accessibilityHidden(true)
        }
        .chartYAxis {
            AxisMarks { value in
                AxisGridLine()
                AxisValueLabel {
                    if let amount = value.as(Double.self) {
                        Text(Money(major: Decimal(amount), currencyCode: currencyCode).compactFormatted(locale: locale))
                    }
                }
            }
        }
        .frame(height: 200)
        .padding(.vertical, 8)
        .task { await rise() }
    }

    /// docs/MOTION.md, Charts: bars grow from the baseline on first appear only,
    /// `appSmooth`, 30 ms apart, at most seven groups. Reduce Motion shows them grown.
    static let maxGroups = 7
    static let stagger: Duration = .milliseconds(30)

    /// The stagger group of the bar at `index`: consecutive bars share one, left to right.
    static func group(of index: Int, count: Int) -> Int {
        guard count > 0 else { return 0 }
        let groups = min(maxGroups, count)
        return min(groups - 1, index * groups / count)
    }

    private func hasRisen(_ index: Int) -> Bool {
        if reduceMotion { return true }
        guard let risenGroups else { return false }
        return Self.group(of: index, count: days.count) < risenGroups
    }

    private func rise() async {
        let groups = min(Self.maxGroups, days.count)
        // Nothing to grow (Reduce Motion, or no days yet): later bars just appear.
        guard !reduceMotion, groups > 0 else {
            risenGroups = Self.maxGroups
            return
        }
        // Interrupted by leaving the page, it carries on from where it got to.
        let start = risenGroups ?? 0
        guard start < groups else { return }
        for next in (start + 1)...groups {
            if next > 1 {
                do { try await Task.sleep(for: Self.stagger) } catch { return }
            }
            guard !Task.isCancelled else { return }
            withAnimation(.appSmooth) { risenGroups = next }
        }
        // Done: every bar shows at full height from here on, whatever the period.
        risenGroups = Self.maxGroups
    }

    /// Over-the-number days are amber; with Differentiate Without Color they're also striped.
    private func barFill(isOver: Bool) -> AnyShapeStyle {
        guard isOver else { return AnyShapeStyle(Palette.violet) }
        return ChartStyle.fill(color: Palette.care, pattern: withoutColor ? .diagonal : .solid, scheme: colorScheme)
    }

    private func money(_ minor: Int) -> String {
        Money(minorUnits: minor, currencyCode: currencyCode).formatted(locale: locale)
    }

    private func major(_ minor: Int) -> Double {
        let digits = CurrencyInfo.fractionDigits(for: currencyCode)
        var scale = 1.0
        for _ in 0..<digits { scale *= 10 }
        return Double(minor) / scale
    }
}
