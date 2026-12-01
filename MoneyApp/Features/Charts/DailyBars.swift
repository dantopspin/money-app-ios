import Charts
import SwiftUI

/// Everyday spending per day, with today's daily number as a reference line.
struct DailyBars: View {
    let days: [ChartsModel.DayTotal]
    let dailyAllowance: Int
    let currencyCode: String
    @Environment(\.locale) private var locale
    @Environment(\.accessibilityDifferentiateWithoutColor) private var withoutColor
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var colorScheme
    /// How many leading bars have risen to their full height in the current wave.
    @State private var revealedCount = 0

    var body: some View {
        Chart {
            ForEach(Array(days.enumerated()), id: \.element.id) { index, day in
                let shownTotal = index < revealedCount ? day.total : 0
                BarMark(
                    x: .value("Day", day.day, unit: .day),
                    y: .value("Spent", major(shownTotal))
                )
                .foregroundStyle(barFill(isOver: day.total > dailyAllowance))
                .cornerRadius(Metrics.chartMarkRadius)
                .accessibilityLabel(Text(day.day, format: .dateTime.weekday(.wide).day().month()))
                .accessibilityValue(Text(day.total > dailyAllowance
                    ? "\(money(day.total)), over the daily number"
                    : "\(money(day.total))"))
            }
            RuleMark(y: .value("Daily number", major(dailyAllowance)))
                .foregroundStyle(Palette.iron)
                .lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 4]))
                .annotation(position: .top, alignment: .leading) {
                    Text("Daily number")
                        .font(.caption)
                        .foregroundStyle(Palette.iron)
                }
        }
        .chartYScale(domain: 0...yUpperBound)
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
        .animation(reduceMotion ? nil : .appSmooth, value: revealedCount)
        .animation(reduceMotion ? nil : .appSmooth, value: dailyAllowance)
        .frame(height: 200)
        .padding(.vertical, 8)
        .task(id: seriesSignature) {
            await runBarWave()
        }
    }

    private struct SeriesSignature: Equatable {
        struct Point: Equatable {
            let day: Date
            let total: Int
        }

        let reduceMotion: Bool
        let points: [Point]
    }

    private var seriesSignature: SeriesSignature {
        SeriesSignature(
            reduceMotion: reduceMotion,
            points: days.map { SeriesSignature.Point(day: $0.day, total: $0.total) }
        )
    }

    /// Stable Y-axis ceiling so the scale and "Daily number" rule don't jump while bars rise.
    private var yUpperBound: Double {
        let maxSpent = days.map(\.total).max() ?? 0
        let peak = max(0, max(maxSpent, dailyAllowance))
        return max(1, major(peak) * 1.12)
    }

    /// Left-to-right height ripple on first appear and period changes (at most 8 batches).
    @MainActor
    private func runBarWave() async {
        let count = days.count
        guard count > 0 else {
            revealedCount = 0
            return
        }
        if reduceMotion {
            revealedCount = count
            return
        }

        // Commit the zero-height frame without animating the reset so the wave rises cleanly.
        var reset = Transaction()
        reset.disablesAnimations = true
        withTransaction(reset) { revealedCount = 0 }

        let batches = min(count, 8)
        for batch in 1...batches {
            do { try await Task.sleep(for: .milliseconds(22)) } catch { return }
            guard !Task.isCancelled else { return }
            if reduceMotion {
                revealedCount = count
                return
            }
            let nextCount = (batch * count + batches - 1) / batches
            revealedCount = min(count, nextCount)
        }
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
