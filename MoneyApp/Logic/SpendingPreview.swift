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

    init?(amount: Int, allowance: DailyAllowance, forecast: PaydayForecast, setAside: Int,
          extraSavings: Int = 0, delay: Int = 0, extraBills: Int = 0) {
        guard amount >= 0, extraSavings >= 0, extraBills >= 0, (0...14).contains(delay),
              allowance.daysLeft > 0, allowance.daysLeft <= Int.max - delay, !allowance.isEstimate else { return nil }
        let days = allowance.daysLeft + delay
        let funds = forecast.afterBills.subtractingClamped(extraSavings).subtractingClamped(extraBills)
        let daily = extraSavings == 0 && delay == 0 && extraBills == 0 ? allowance.dailyAmount :
            AllowanceCalculator.divideRounded(funds.addingClamped(allowance.spentToday), by: days)
        today = daily.subtractingClamped(allowance.spentToday).subtractingClamped(amount)
        let left = funds.subtractingClamped(amount)
        afterBills = left
        tomorrow = days > 1 ? AllowanceCalculator.divideRounded(left, by: days - 1) : nil
        monthEndLeft = forecast.monthEndLeft.map { $0.subtractingClamped(amount).subtractingClamped(extraSavings) }
        projectedLeft = forecast.projectedLeft.subtractingClamped(amount).subtractingClamped(extraSavings)
            .subtractingClamped(extraBills).subtractingClamped(forecast.everydayPace.multipliedClamped(by: delay))
        let deficit = max(0, 0.subtractingClamped(left))
        reserveAtRisk = min(deficit, max(0, setAside).addingClamped(extraSavings))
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
