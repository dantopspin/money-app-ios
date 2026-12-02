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

    var body: some View {
        Chart {
            ForEach(days) { day in
                BarMark(
                    x: .value("Day", day.day, unit: .day),
                    y: .value("Spent", major(day.total))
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
