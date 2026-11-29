import Foundation

/// Chart data derived from the store's payments for the current period.
@MainActor
struct ChartsModel {
    struct Slice: Identifiable, Hashable {
        let category: SpendCategory
        let total: Int
        var id: SpendCategory { category }
    }

    struct DayTotal: Identifiable, Hashable {
        let day: Date
        let total: Int
        var id: Date { day }
    }

    let categorySlices: [Slice]
    let dailyTotals: [DayTotal]
    let trackedDays: Int
    let paymentCount: Int
    /// Everyday spending ÷ days actually tracked (never calendar days).
    let dailyAverage: Int
    let biggestPayment: Payment?

    init(store: MoneyStore) {
        let calendar = store.calendar
        let everyday = store.payments.filter { store.plan.contains($0.date) && $0.isSpending }

        categorySlices = Dictionary(grouping: everyday, by: \.category)
            .map { Slice(category: $0.key, total: $0.value.sum) }
            .sorted { $0.total > $1.total }

        dailyTotals = Dictionary(grouping: everyday.filter(\.isEveryday)) { calendar.startOfDay(for: $0.date) }
            .map { DayTotal(day: $0.key, total: $0.value.sum) }
            .sorted { $0.day < $1.day }

        trackedDays = store.forecast.trackedDays
        paymentCount = store.trackedPaymentCount
        dailyAverage = store.forecast.everydayPace
        biggestPayment = everyday.max { $0.planAmount.minorUnits < $1.planAmount.minorUnits }
    }

    var hasEnoughForInsights: Bool {
        trackedDays >= PaydayForecast.minimumTrackedDays && paymentCount >= PaydayForecast.minimumPaymentsForInsights
    }

    var biggestDay: DayTotal? {
        dailyTotals.max { $0.total < $1.total }
    }

    /// Share of everyday spending that happened on Saturday or Sunday.
    func weekendShare(calendar: Calendar) -> Double {
        let total = dailyTotals.reduce(0) { $0 + $1.total }
        guard total > 0 else { return 0 }
        let weekend = dailyTotals.filter { calendar.isDateInWeekend($0.day) }.reduce(0) { $0 + $1.total }
        return Double(weekend) / Double(total)
    }
}
