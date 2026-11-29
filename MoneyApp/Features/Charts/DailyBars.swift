import Charts
import SwiftUI

/// Everyday spending per day, with today's daily number as a reference line.
struct DailyBars: View {
    let days: [ChartsModel.DayTotal]
    let dailyAllowance: Int
    let currencyCode: String
    @Environment(\.locale) private var locale

    var body: some View {
        Chart {
            ForEach(days) { day in
                BarMark(
                    x: .value("Day", day.day, unit: .day),
                    y: .value("Spent", major(day.total))
                )
                .foregroundStyle(day.total > dailyAllowance ? Palette.care : Palette.violet)
                .cornerRadius(4)
            }
            RuleMark(y: .value("Daily number", major(dailyAllowance)))
                .foregroundStyle(Palette.iron)
                .lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 4]))
                .annotation(position: .top, alignment: .leading) {
                    Text("Daily number")
                        .font(.caption)
                        .foregroundStyle(.secondary)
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

    private func major(_ minor: Int) -> Double {
        let digits = CurrencyInfo.fractionDigits(for: currencyCode)
        var scale = 1.0
        for _ in 0..<digits { scale *= 10 }
        return Double(minor) / scale
    }
}
