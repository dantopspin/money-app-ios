import Foundation

/// Read-only summaries use frozen plan valuations and never count transfers as spending.
enum EverydayInsights {
    struct Totals: Equatable {
        var out = 0
        var income = 0
        var unvalued = 0
        var categories: [SpendCategory: Int] = [:]
        var recordedPay = 0
        var paidBills = 0
        var categoryEntries: [SpendCategory: Int] = [:]
        var groceryEntries = 0
        var everydayEntries = 0

        mutating func include(_ payment: Payment, currency: String) {
            guard payment.kind != .move else { return }
            guard let amount = EverydayInsights.frozenValue(payment, currency: currency) else {
                unvalued += 1
                return
            }
            if payment.kind == .moneyOut {
                out = out.addingClamped(amount)
                if payment.billID != nil { paidBills = paidBills.addingClamped(amount) }
                categoryEntries[payment.category, default: 0] += 1
                categories[payment.category, default: 0] = categories[payment.category, default: 0].addingClamped(amount)
                if payment.isEveryday, payment.attachmentFilename == nil, payment.addedBy == nil {
                    everydayEntries += 1
                    if payment.category == .groceries { groceryEntries += 1 }
                }
            } else {
                income = income.addingClamped(amount)
                if payment.category == .income { recordedPay = recordedPay.addingClamped(amount) }
            }
        }
    }

    enum ProTip: Equatable {
        case receipts(Int), shortcuts(Int)

        static func suggestion(for totals: Totals, forecast: PaydayForecast, now: Date,
                               hidden: Bool, pausedUntil: Double) -> Self? {
            guard !hidden, pausedUntil <= now.timeIntervalSince1970,
                  totals.unvalued == 0, forecast.afterBills >= 0,
                  forecast.isEarlyGuess || forecast.projectedLeft >= 0 else { return nil }
            if totals.groceryEntries >= 3 { return .receipts(totals.groceryEntries) }
            if totals.everydayEntries >= 6 { return .shortcuts(totals.everydayEntries) }
            return nil
        }

        static func pauseEnd(from now: Date, calendar: Calendar) -> Double {
            (calendar.date(byAdding: .day, value: 14, to: now) ?? now).timeIntervalSince1970
        }
    }

    struct Reduction: Equatable {
        let category: SpendCategory
        let difference: Int
        let percent: Int
    }

    /// Compare categories with repeated observations on both sides. Rank by
    /// absolute difference so a tiny charge cannot lead on percentage alone.
    static func reduction(current: Totals, previous: Totals) -> Reduction? {
        guard current.unvalued == 0, previous.unvalued == 0 else { return nil }
        var best: Reduction?
        for (category, amount) in current.categories {
            guard let prior = previous.categories[category], prior > amount, amount > 0,
                  current.categoryEntries[category, default: 0] >= 3,
                  previous.categoryEntries[category, default: 0] >= 3 else { continue }
            let change = prior - amount
            let percent = Int((Double(change) / Double(prior) * 100).rounded())
            guard percent >= 10 else { continue }
            if let best, best.difference > change ||
                (best.difference == change && best.category.rawValue < category.rawValue) { continue }
            best = Reduction(category: category, difference: change, percent: min(99, percent))
        }
        return best
    }

    struct DailyPattern: Equatable {
        let weekend: Int
        let weekday: Int
    }

    /// Include days with no spending in each denominator. Require spending
    /// across multiple days of both kinds before showing a comparison.
    static func pattern(daily: [Date: Int], end: Date, calendar: Calendar) -> DailyPattern? {
        guard daily.count >= 10 else { return nil }
        var totals = [0, 0], days = [0, 0], active = [0, 0]
        for offset in 1...30 {
            guard let day = calendar.date(byAdding: .day, value: -offset, to: end) else { return nil }
            let index = calendar.isDateInWeekend(day) ? 1 : 0
            days[index] += 1
            if let amount = daily[day], amount > 0 {
                totals[index] = totals[index].addingClamped(amount)
                active[index] += 1
            }
        }
        guard active.min() ?? 0 >= 3 else { return nil }
        let weekend = AllowanceCalculator.divideRounded(totals[1], by: days[1])
        let weekday = AllowanceCalculator.divideRounded(totals[0], by: days[0])
        guard Double(max(weekend, weekday)) > Double(min(weekend, weekday)) * 1.2 else { return nil }
        return DailyPattern(weekend: weekend, weekday: weekday)
    }

    static func totals(_ payments: [Payment], in interval: DateInterval, currency: String) -> Totals {
        var result = Totals()
        for payment in payments where payment.date >= interval.start && payment.date < interval.end {
            result.include(payment, currency: currency)
        }
        return result
    }

    static func frozenValue(_ payment: Payment, currency: String) -> Int? {
        if payment.amount.currencyCode == currency { return payment.amount.minorUnits }
        guard !payment.isConversionPending(planCurrency: currency), payment.planAmount.currencyCode == currency else { return nil }
        return payment.planAmount.minorUnits
    }

    static func monthDays(_ month: DateInterval, calendar: Calendar) -> [Date?] {
        let leading = (calendar.component(.weekday, from: month.start) - calendar.firstWeekday + 7) % 7
        var result = Array<Date?>(repeating: nil, count: leading)
        var day = month.start
        while day < month.end {
            result.append(day)
            guard let next = calendar.date(byAdding: .day, value: 1, to: day), next > day else { break }
            day = next
        }
        return result
    }
}
