import Foundation

/// Read-only summaries use frozen plan valuations and never count transfers as spending.
enum EverydayInsights {
    struct Totals: Equatable {
        var out = 0
        var income = 0
        var unvalued = 0
        var categories: [SpendCategory: Int] = [:]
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
                categories[payment.category, default: 0] = categories[payment.category, default: 0].addingClamped(amount)
                if payment.isEveryday, payment.attachmentFilename == nil, payment.addedBy == nil {
                    everydayEntries += 1
                    if payment.category == .groceries { groceryEntries += 1 }
                }
            } else {
                income = income.addingClamped(amount)
            }
        }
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
