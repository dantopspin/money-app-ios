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

    /// The period being shown. Offset 0 is the current plan period, −1 the one before.
    let interval: DateInterval
    let offset: Int
    let calendar: Calendar
    let comparisonChange: Double?

    init(store: MoneyStore, offset: Int = 0) {
        let calendar = store.calendar
        let interval = ChartsModel.interval(offset: offset, plan: store.plan, calendar: calendar)
        self.interval = interval
        self.offset = offset
        self.calendar = calendar

        let inPeriod = store.payments.filter { $0.date >= interval.start && $0.date < interval.end && $0.date <= store.now }
        let spending = inPeriod.filter(\.isSpending)
        let everyday = spending.filter(\.isEveryday)

        categorySlices = Dictionary(grouping: spending, by: \.category)
            .map { Slice(category: $0.key, total: $0.value.sum) }
            .sorted { $0.total > $1.total }

        dailyTotals = Dictionary(grouping: everyday) { calendar.startOfDay(for: $0.date) }
            .map { DayTotal(day: $0.key, total: $0.value.sum) }
            .sorted { $0.day < $1.day }

        // Tracked days: from the later of period start and the first payment,
        // to the earlier of period end and today. Never calendar days.
        let today = calendar.startOfDay(for: store.now)
        let lastDay = min(calendar.date(byAdding: .day, value: -1, to: interval.end) ?? interval.end, today)
        if let first = inPeriod.map(\.date).min() {
            let start = calendar.startOfDay(for: max(interval.start, first))
            trackedDays = max(1, (calendar.dateComponents([.day], from: start, to: lastDay).day ?? 0) + 1)
        } else {
            trackedDays = 0
        }
        paymentCount = inPeriod.count
        dailyAverage = trackedDays > 0 ? AllowanceCalculator.divideRounded(everyday.sum, by: trackedDays) : 0
        biggestPayment = spending.max { $0.planAmount.minorUnits < $1.planAmount.minorUnits }
        totalSpent = spending.sum
        previousTotalSpent = {
            let previous = ChartsModel.interval(offset: offset - 1, plan: store.plan, calendar: calendar)
            let total = store.payments.filter { $0.isSpending && $0.date >= previous.start && $0.date < previous.end }.sum
            return total > 0 ? total : nil
        }()
        let previous = ChartsModel.interval(offset: offset - 1, plan: store.plan, calendar: calendar)
        comparisonChange = Self.fairComparison(payments: store.payments, current: interval, previous: previous, now: store.now, calendar: calendar)
    }

    let totalSpent: Int
    /// Spending in the period before, or `nil` when nothing was tracked then.
    let previousTotalSpent: Int?

    /// Compare equal elapsed windows, never a partial cycle against a full one.
    static func fairComparison(payments: [Payment], current: DateInterval, previous: DateInterval, now: Date, calendar: Calendar) -> Double? {
        let todayEnd = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: now)) ?? now
        let elapsed = calendar.dateComponents([.day], from: current.start, to: min(current.end, todayEnd)).day ?? 0
        let previousDays = calendar.dateComponents([.day], from: previous.start, to: previous.end).day ?? 0
        let days = min(elapsed, previousDays)
        guard days >= PaydayForecast.minimumTrackedDays,
              let currentEnd = calendar.date(byAdding: .day, value: days, to: current.start),
              let previousEnd = calendar.date(byAdding: .day, value: days, to: previous.start) else { return nil }
        let currentPayments = payments.filter { $0.date >= current.start && $0.date < currentEnd && $0.date <= now }
        let previousPayments = payments.filter { $0.date >= previous.start && $0.date < previousEnd }
        guard currentPayments.count >= PaydayForecast.minimumPaymentsForInsights,
              previousPayments.count >= PaydayForecast.minimumPaymentsForInsights else { return nil }
        let prior = previousPayments.filter(\.isSpending).sum
        guard prior > 0 else { return nil }
        return (Double(currentPayments.filter(\.isSpending).sum) - Double(prior)) / Double(prior)
    }

    /// Calendar rhythm when known; otherwise retain the original fixed-length fallback.
    static func interval(offset: Int, plan: SpendingPlan, calendar: Calendar) -> DateInterval {
        let length = max(1, calendar.dateComponents([.day], from: calendar.startOfDay(for: plan.start), to: calendar.startOfDay(for: plan.end)).day ?? 30)
        if offset == 0 { return DateInterval(start: plan.start, end: plan.end) }
        if let rhythm = plan.rhythm, rhythm != .changes {
            func shifted(_ date: Date, by periods: Int) -> Date {
                switch rhythm {
                case .monthly: calendar.date(byAdding: .month, value: periods, to: date) ?? date
                case .weekly: calendar.date(byAdding: .day, value: periods * 7, to: date) ?? date
                case .everyTwoWeeks: calendar.date(byAdding: .day, value: periods * 14, to: date) ?? date
                case .changes: date
                }
            }
            let anchor = offset < 0 ? plan.start : plan.end
            let startOffset = offset < 0 ? offset : offset - 1
            let start = shifted(anchor, by: startOffset)
            let end = shifted(anchor, by: startOffset + 1)
            if end > start { return DateInterval(start: start, end: end) }
        }
        let start = calendar.date(byAdding: .day, value: length * offset, to: plan.start) ?? plan.start
        let end = calendar.date(byAdding: .day, value: length, to: start) ?? plan.end
        return DateInterval(start: start, end: end)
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
