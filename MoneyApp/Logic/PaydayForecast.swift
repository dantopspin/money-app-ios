import Foundation

/// "By payday you'll have £X" and the plan's pace.
struct PaydayForecast: Equatable, Sendable {
    /// Plan left at payday if you keep your current pace. Negative means over.
    let projectedLeft: Int
    /// Everyday spending per tracked day.
    let everydayPace: Int
    let trackedDays: Int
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
        let spending = payments.filter { plan.contains($0.date) && $0.isSpending && $0.date < tomorrow }
        let hold = max(0, plan.spendable)
        func units(_ payment: Payment) -> Int {
            payment.allowanceUnits(in: plan.currencyCode, rates: rates, unresolvedHold: hold)
        }
        let spentSoFar = spending.map(units).clampedSum

        let unpaid = bills
            .filter { !$0.isPaid && $0.dueDate < plan.end }
            .reduce(0) { $0.addingClamped($1.reservedUnits(in: plan.currencyCode, rates: rates, unresolvedHold: hold)) }

        let firstPayment = payments.filter { plan.contains($0.date) }.map(\.date).min()
        let trackingStart = calendar.startOfDay(for: max(plan.start, firstPayment ?? today))
        let trackedDays = max(1, (calendar.dateComponents([.day], from: trackingStart, to: today).day ?? 0) + 1)

        let everyday = spending.filter(\.isEveryday).map(units).clampedSum
        let pace = AllowanceCalculator.divideRounded(everyday, by: trackedDays)
        let daysAfterToday = AllowanceCalculator.daysLeft(from: today, to: plan.end, calendar: calendar) - 1

        let projected = spentSoFar.addingClamped(unpaid).addingClamped(pace.multipliedClamped(by: max(0, daysAfterToday)))
        let hasAnyPayment = firstPayment != nil
        return PaydayForecast(
            projectedLeft: plan.limit.minorUnits.subtractingClamped(projected),
            everydayPace: pace,
            trackedDays: hasAnyPayment ? trackedDays : 0
        )
    }
}
