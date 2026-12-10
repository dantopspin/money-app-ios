import Foundation

/// Chart data derived from the store's payments for the current period.
@MainActor
struct ChartsModel {
    struct Slice: Identifiable, Hashable {
        let category: SpendCategory
        let total: Int
        var id: SpendCategory { category }
    }

    /// Shared by both chart modes and the legend; use Double to avoid integer overflow.
    static func categoryShare(_ slice: Slice, in slices: [Slice]) -> Double {
        let total = slices.reduce(0.0) { $0 + Double($1.total) }
        return total > 0 ? Double(slice.total) / total : 0
    }

    static func validSelection(_ selection: SpendCategory?, in slices: [Slice]) -> SpendCategory? {
        guard let selection, slices.contains(where: { $0.category == selection }) else { return nil }
        return selection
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
    let customRange: HistoryDateRange?
    let cycleLimit: Int?
    let now: Date
    let utilization: CycleUtilization?
    let unvaluedCount: Int
    let paceRemaining: Int?

    struct CycleUtilization: Equatable {
        let spent: Int
        let reserved: Int
        let remaining: Int
        let overBy: Int

        init?(limit: Int?, spent: Int, reserved: Int) {
            guard let limit, limit > 0 else { return nil }
            self.spent = max(0, spent)
            self.reserved = max(0, reserved)
            let free = limit.subtractingClamped(self.spent).subtractingClamped(self.reserved)
            remaining = max(0, free)
            overBy = max(0, 0.subtractingClamped(free))
        }
    }

    static func pace(limit: Int, reserved: Int, dailyAverage: Int, days: Int, paidBills: Int = 0) -> Int {
        let (product, overflow) = max(0, dailyAverage).multipliedReportingOverflow(by: max(0, days))
        return limit.subtractingClamped(reserved).subtractingClamped(paidBills).subtractingClamped(overflow ? Int.max : product)
    }

    init(store: MoneyStore, offset: Int = 0, customRange: HistoryDateRange? = nil) {
        let calendar = store.calendar
        let interval = customRange.map { Self.interval(for: $0, calendar: calendar) }
            ?? Self.interval(offset: offset, plan: store.plan, calendar: calendar)
        self.interval = interval
        self.offset = offset
        self.calendar = calendar
        self.customRange = customRange
        self.now = store.now
        if customRange != nil {
            cycleLimit = nil
        } else if offset == 0 {
            cycleLimit = store.plan.limit.minorUnits
        } else if offset < 0 {
            cycleLimit = store.archivedCycles.last {
                $0.start == interval.start && $0.end == interval.end && $0.limit.currencyCode == store.currencyCode
            }?.limit.minorUnits
        } else {
            cycleLimit = nil
        }

        let previousInterval: DateInterval? = customRange == nil
            ? Self.interval(offset: offset - 1, plan: store.plan, calendar: calendar)
            : nil
        let today = calendar.startOfDay(for: store.now)
        let todayEnd = calendar.date(byAdding: .day, value: 1, to: today) ?? store.now

        // Precompute fair-comparison boundaries so we collect current, previous,
        // and fair-comparison stats in a single O(N) pass over `store.payments`.
        let comparisonBounds: (currentEnd: Date, previousEnd: Date)? = previousInterval.flatMap { previous in
            let elapsed = calendar.dateComponents([.day], from: interval.start, to: min(interval.end, todayEnd)).day ?? 0
            let previousDays = calendar.dateComponents([.day], from: previous.start, to: previous.end).day ?? 0
            let days = min(elapsed, previousDays)
            guard days >= PaydayForecast.minimumTrackedDays,
                  let currentEnd = calendar.date(byAdding: .day, value: days, to: interval.start),
                  let previousEnd = calendar.date(byAdding: .day, value: days, to: previous.start) else { return nil }
            return (currentEnd, previousEnd)
        }

        var categoryTotals: [SpendCategory: Int] = [:]
        var everydayByDay: [Date: Int] = [:]
        var lastDay: DateInterval?
        var firstInPeriodDate: Date?
        var inPeriodCount = 0
        var everydaySum = 0
        var paidBillsSum = 0
        var spendingSum = 0
        var missingSpending = 0
        var maxSpending: Payment?
        var previousSpentSum = 0
        var fairCurrentCount = 0
        var fairCurrentSpent = 0
        var fairPreviousCount = 0
        var fairPreviousSpent = 0

        for payment in store.payments {
            let date = payment.date
            if date >= interval.start && date < interval.end && date <= store.now {
                inPeriodCount += 1
                if let first = firstInPeriodDate {
                    if date < first { firstInPeriodDate = date }
                } else {
                    firstInPeriodDate = date
                }
                if payment.isSpending {
                    let units = payment.planAmount.minorUnits
                    spendingSum = spendingSum.addingClamped(units)
                    categoryTotals[payment.category, default: 0] = categoryTotals[payment.category, default: 0].addingClamped(units)
                    if let currentMax = maxSpending {
                        if units > currentMax.planAmount.minorUnits { maxSpending = payment }
                    } else {
                        maxSpending = payment
                    }
                    if payment.isConversionPending(planCurrency: store.currencyCode) {
                        missingSpending += 1
                    }
                    if payment.isEveryday {
                        everydaySum = everydaySum.addingClamped(units)
                        let dayStart: Date
                        if let cached = lastDay, date >= cached.start && date < cached.end {
                            dayStart = cached.start
                        } else {
                            dayStart = calendar.startOfDay(for: date)
                            if let nextDay = calendar.date(byAdding: .day, value: 1, to: dayStart) {
                                lastDay = DateInterval(start: dayStart, end: nextDay)
                            }
                        }
                        everydayByDay[dayStart, default: 0] = everydayByDay[dayStart, default: 0].addingClamped(units)
                    } else {
                        paidBillsSum = paidBillsSum.addingClamped(units)
                    }
                }
                if let bounds = comparisonBounds, date < bounds.currentEnd {
                    fairCurrentCount += 1
                    if payment.isSpending {
                        fairCurrentSpent = fairCurrentSpent.addingClamped(payment.planAmount.minorUnits)
                    }
                }
            }
            if let previous = previousInterval, date >= previous.start && date < previous.end {
                if payment.isSpending {
                    previousSpentSum = previousSpentSum.addingClamped(payment.planAmount.minorUnits)
                }
                if let bounds = comparisonBounds, date < bounds.previousEnd {
                    fairPreviousCount += 1
                    if payment.isSpending {
                        fairPreviousSpent = fairPreviousSpent.addingClamped(payment.planAmount.minorUnits)
                    }
                }
            }
        }

        categorySlices = categoryTotals
            .map { Slice(category: $0.key, total: $0.value) }
            .filter { $0.total > 0 }
            .sorted { $0.total == $1.total ? $0.category.systemImage < $1.category.systemImage : $0.total > $1.total }

        dailyTotals = everydayByDay
            .map { DayTotal(day: $0.key, total: $0.value) }
            .sorted { $0.day < $1.day }

        // Tracked days: from the later of period start and the first payment,
        // to the earlier of period end and today. Never calendar days.
        let lastDayBoundary = min(calendar.date(byAdding: .day, value: -1, to: interval.end) ?? interval.end, today)
        if customRange != nil {
            // Explicit dates mean the selected elapsed calendar days, including zero-spend days.
            // Do not dilute an average with dates that have not happened yet.
            trackedDays = max(0, (calendar.dateComponents([.day], from: interval.start, to: lastDayBoundary).day ?? -1) + 1)
        } else if let first = firstInPeriodDate {
            let start = calendar.startOfDay(for: max(interval.start, first))
            trackedDays = max(1, (calendar.dateComponents([.day], from: start, to: lastDayBoundary).day ?? 0) + 1)
        } else {
            trackedDays = 0
        }
        paymentCount = inPeriodCount
        dailyAverage = trackedDays > 0 ? AllowanceCalculator.divideRounded(everydaySum, by: trackedDays) : 0
        biggestPayment = maxSpending
        totalSpent = spendingSum
        let current = customRange == nil && offset == 0
        let unpaid = current ? store.bills.filter { !$0.isPaid && $0.dueDate < store.plan.end } : []
        let reserved = current ? (store.plan.setAside ?? 0).addingClamped(unpaid.reduce(0) { $0.addingClamped($1.reservedUnits(in: store.currencyCode, rates: store.rates, unresolvedHold: max(0, store.plan.spendable))) }) : 0
        utilization = CycleUtilization(limit: cycleLimit, spent: spendingSum, reserved: reserved)
        let missing = missingSpending + unpaid.count { $0.isValuationPending(planCurrency: store.currencyCode) }
        unvaluedCount = missing
        let elapsed = (calendar.dateComponents([.day], from: interval.start, to: today).day ?? -1) + 1
        if current, let limit = cycleLimit, limit > 0, elapsed >= 3, store.now >= interval.start, store.now < interval.end, trackedDays > 0, missing == 0 {
            // The daily average excludes bills; paid bills must still be deducted once.
            paceRemaining = Self.pace(limit: limit, reserved: reserved, dailyAverage: dailyAverage, days: store.plan.days(calendar: calendar), paidBills: paidBillsSum)
        } else {
            paceRemaining = nil
        }
        if customRange != nil {
            // A custom range has no corresponding prior pay cycle.
            previousTotalSpent = nil
            comparisonChange = nil
        } else {
            previousTotalSpent = previousSpentSum > 0 ? previousSpentSum : nil
            if comparisonBounds != nil,
               fairCurrentCount >= PaydayForecast.minimumPaymentsForInsights,
               fairPreviousCount >= PaydayForecast.minimumPaymentsForInsights,
               fairPreviousSpent > 0 {
                comparisonChange = (Double(fairCurrentSpent) - Double(fairPreviousSpent)) / Double(fairPreviousSpent)
            } else {
                comparisonChange = nil
            }
        }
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

    /// History's inclusive calendar days become a half-open chart interval.
    static func interval(for range: HistoryDateRange, calendar: Calendar) -> DateInterval {
        let start = calendar.startOfDay(for: min(range.start, range.end))
        let last = calendar.startOfDay(for: max(range.start, range.end))
        let end = calendar.date(byAdding: .day, value: 1, to: last) ?? last
        return DateInterval(start: start, end: end)
    }

    var isCurrentCycle: Bool { customRange == nil && offset == 0 }

    /// Calendar rhythm when known; otherwise retain the original fixed-length fallback.
    static func interval(offset: Int, plan: SpendingPlan, calendar: Calendar) -> DateInterval {
        let length = max(1, calendar.dateComponents([.day], from: calendar.startOfDay(for: plan.start), to: calendar.startOfDay(for: plan.end)).day ?? 30)
        if offset == 0 { return DateInterval(start: plan.start, end: plan.end) }
        if let rhythm = plan.rhythm, rhythm != .changes {
            func shifted(_ date: Date, by periods: Int) -> Date {
                switch rhythm {
                case .monthly: PayRhythm.monthlyBoundary(from: date, by: periods, anchorDay: plan.resolvedMonthlyAnchor(calendar: calendar), calendar: calendar)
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
        let total = dailyTotals.reduce(0.0) { $0 + Double($1.total) }
        guard total > 0 else { return 0 }
        let weekend = dailyTotals.filter { calendar.isDateInWeekend($0.day) }.reduce(0.0) { $0 + Double($1.total) }
        return weekend / total
    }
}
