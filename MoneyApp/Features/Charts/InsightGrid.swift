import SwiftUI

/// Four tiles. Averages use tracked days only. Biggest day and weekend share wait
/// for 7 tracked days and 10 payments, so one payment never reads as "100% weekend".
/// Amounts shrink to fit; they're never cut off with "…".
struct InsightGrid: View {
    @Environment(MoneyStore.self) private var store
    let model: ChartsModel
    let currencyCode: String
    @Environment(\.locale) private var locale
    @Environment(\.calendar) private var calendar
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: dynamicTypeSize.isAccessibilitySize ? 1 : 2), spacing: 10) {
            InsightTile(
                title: "Daily average",
                value: money(model.dailyAverage),
                detail: "Over ^[\(model.trackedDays) tracked day](inflect: true)",
                systemImage: "calendar"
            )

            if let biggest = model.biggestPayment {
                InsightTile(
                    title: "Biggest buy",
                    value: biggest.amount.formatted(locale: locale),
                    detail: "\(store.displayTitle(for: biggest))",
                    systemImage: store.categorySymbol(biggest.category)
                )
            }

            if model.hasEnoughForInsights, let day = model.biggestDay {
                InsightTile(
                    title: "Biggest day",
                    value: money(day.total),
                    detail: "\(day.day.formatted(.dateTime.weekday(.wide).day().month().locale(locale)))",
                    systemImage: "flame"
                )
                InsightTile(
                    title: "At the weekend",
                    value: model.weekendShare(calendar: model.calendar).formatted(.percent.precision(.fractionLength(0))),
                    detail: "Of everyday spending",
                    systemImage: "sun.max"
                )
            } else {
                InsightTile(
                    title: "More soon",
                    value: model.trackedDays >= PaydayForecast.minimumTrackedDays
                        ? "\(min(model.paymentCount, PaydayForecast.minimumPaymentsForInsights))/\(PaydayForecast.minimumPaymentsForInsights)"
                        : "\(min(model.trackedDays, PaydayForecast.minimumTrackedDays))/\(PaydayForecast.minimumTrackedDays)",
                    detail: "Biggest day and weekend share show after 7 days and 10 payments.",
                    systemImage: "hourglass"
                )
            }
        }
    }

    private func money(_ minor: Int) -> String {
        Money(minorUnits: minor, currencyCode: currencyCode).formatted(locale: locale)
    }
}
