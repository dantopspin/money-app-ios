import Foundation

/// A one-off purchase from the plan. Keep the observed daily pace fixed so the
/// hypothetical purchase isn't repeated on every remaining day.
struct SpendingPreview: Equatable {
    let today: Int
    let tomorrow: Int?
    let projectedLeft: Int
    let monthEndLeft: Int?
    let afterBills: Int
    let reserveAtRisk: Int
    let shortfall: Int

    init?(amount: Int, allowance: DailyAllowance, forecast: PaydayForecast, setAside: Int) {
        guard amount >= 0, !allowance.isEstimate else { return nil }
        today = allowance.remainingToday.subtractingClamped(amount)
        let left = forecast.afterBills.subtractingClamped(amount)
        afterBills = left
        tomorrow = allowance.daysLeft > 1
            ? AllowanceCalculator.divideRounded(left, by: allowance.daysLeft - 1) : nil
        monthEndLeft = forecast.monthEndLeft.map { $0.subtractingClamped(amount) }
        projectedLeft = forecast.projectedLeft.subtractingClamped(amount)
        let deficit = max(0, 0.subtractingClamped(left))
        reserveAtRisk = min(deficit, max(0, setAside))
        shortfall = deficit - reserveAtRisk
    }
}

extension Payment {
    /// A warning only. Same-day merchant repeats can be legitimate purchases.
    func hasLikelyDuplicate(in payments: [Payment], calendar: Calendar) -> Bool {
        guard kind != .move, billID == nil, let day = calendar.dateInterval(of: .day, for: date) else { return false }
        let key = MerchantRule.normalized(note)
        return payments.reversed().contains { other in
            guard other.id != id, other.kind == kind, other.cardID == cardID,
                  other.amount == amount, other.date >= day.start, other.date < day.end,
                  other.billID == nil, MerchantRule.normalized(other.note) == key else { return false }
            return !key.isEmpty || (category == other.category && abs(other.date.timeIntervalSince(date)) <= 120)
        }
    }
}
