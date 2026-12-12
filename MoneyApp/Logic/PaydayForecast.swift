import Foundation

/// "By payday you'll have £X" and the plan's pace.
struct PaydayForecast: Equatable, Sendable {
    /// Plan left at payday if you keep your current pace. Negative means over.
    let projectedLeft: Int
    /// Everyday spending per tracked day.
    let everydayPace: Int
    let trackedDays: Int
    /// Exact plan funds after recorded spending, unpaid bills and the reserve.
    var afterBills: Int = 0
    /// Only show month-end when it falls inside the active cycle. Never assume
    /// next cycle's income or roll the current reserve into a different plan.
    var monthEndLeft: Int? = nil
    /// Fewer than 7 tracked days: the UI says "Early guess".
    var isEarlyGuess: Bool { trackedDays < PaydayForecast.minimumTrackedDays }
    var isOnTrack: Bool { projectedLeft >= 0 }

    static let minimumTrackedDays = 7
    /// Biggest day, weekday share and comparisons need this many payments too.
    static let minimumPaymentsForInsights = 10

    /// Projected spending = spending so far + unpaid bills + everyday pace × days left after today.
    /// Everyday pace = everyday spending ÷ days tracked, from the later of period start
    /// and your first payment, bills excluded.
    static func compute(
        plan: SpendingPlan,
        payments: [Payment],
        bills: [Bill],
        now: Date,
        calendar: Calendar,
        rates: RateTable? = nil
    ) -> PaydayForecast {
        let today = calendar.startOfDay(for: now)
        let tomorrow = calendar.date(byAdding: .day, value: 1, to: today) ?? today
        let hold = max(0, plan.spendable)
        var spentSoFar = 0
        var everyday = 0
        var firstPayment: Date?
        for payment in payments where plan.contains(payment.date) && payment.date < tomorrow {
            firstPayment = min(firstPayment ?? payment.date, payment.date)
            guard payment.isSpending else { continue }
            let units = payment.allowanceUnits(in: plan.currencyCode, rates: rates, unresolvedHold: hold)
            spentSoFar = spentSoFar.addingClamped(units)
            if payment.isEveryday { everyday = everyday.addingClamped(units) }
        }

        let nextMonth = calendar.dateInterval(of: .month, for: today)?.end
        var unpaid = 0
        var unpaidThisMonth = 0
        for bill in bills where !bill.isPaid && bill.dueDate < plan.end {
            let value = bill.reservedUnits(in: plan.currencyCode, rates: rates, unresolvedHold: hold)
            unpaid = unpaid.addingClamped(value)
            if let nextMonth, bill.dueDate < nextMonth { unpaidThisMonth = unpaidThisMonth.addingClamped(value) }
        }

        let trackingStart = calendar.startOfDay(for: max(plan.start, firstPayment ?? today))
        let trackedDays = max(1, (calendar.dateComponents([.day], from: trackingStart, to: today).day ?? 0) + 1)

        let pace = AllowanceCalculator.divideRounded(everyday, by: trackedDays)
        let daysAfterToday = AllowanceCalculator.daysLeft(from: today, to: plan.end, calendar: calendar) - 1

        let projected = spentSoFar.addingClamped(unpaid).addingClamped(pace.multipliedClamped(by: max(0, daysAfterToday)))
        let hasAnyPayment = firstPayment != nil
        var monthEndLeft: Int?
        if let nextMonth, nextMonth < plan.end {
            let days = AllowanceCalculator.daysLeft(from: today, to: nextMonth, calendar: calendar) - 1
            monthEndLeft = plan.spendable.subtractingClamped(spentSoFar).subtractingClamped(unpaidThisMonth)
                .subtractingClamped(pace.multipliedClamped(by: days))
        }
        return PaydayForecast(
            projectedLeft: plan.spendable.subtractingClamped(projected),
            everydayPace: pace,
            trackedDays: hasAnyPayment ? trackedDays : 0,
            afterBills: plan.spendable.subtractingClamped(spentSoFar).subtractingClamped(unpaid),
            monthEndLeft: monthEndLeft
        )
    }
}
