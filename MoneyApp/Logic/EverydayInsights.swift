import Foundation

/// Read-only summaries use frozen plan valuations and never count transfers as spending.
enum EverydayInsights {
    struct Totals: Equatable {
        var out = 0
        var income = 0
        var unvalued = 0
        var categories: [SpendCategory: Int] = [:]
    }

    static func totals(_ payments: [Payment], in interval: DateInterval, currency: String) -> Totals {
        var result = Totals()
        for payment in payments where payment.date >= interval.start && payment.date < interval.end && payment.kind != .move {
            guard let amount = frozenValue(payment, currency: currency) else {
                result.unvalued += 1
                continue
            }
            if payment.kind == .moneyOut {
                result.out = result.out.addingClamped(amount)
                result.categories[payment.category] = (result.categories[payment.category] ?? 0).addingClamped(amount)
            } else {
                result.income = result.income.addingClamped(amount)
            }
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
