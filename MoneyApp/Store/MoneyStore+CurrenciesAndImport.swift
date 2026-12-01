import Foundation

extension MoneyStore {
    // MARK: Currencies

    func toPlanCurrency(_ money: Money) -> Money? {
        money.currencyCode == currencyCode ? money : rates?.convert(money, to: currencyCode)
    }

    func withPlanAmount(_ payment: Payment) -> Payment {
        var payment = payment
        guard payment.amount.currencyCode != currencyCode else {
            payment.planAmount = payment.amount
            payment.planRate = nil
            return payment
        }
        if let rate = payment.planRate ?? rates?.rate(from: payment.amount.currencyCode, to: currencyCode) {
            payment.planRate = rate
            payment.planAmount = Money(major: payment.amount.decimalValue * rate, currencyCode: currencyCode)
        } else {
            payment.planAmount = .zero(currencyCode)
        }
        return payment
    }

    var needsRates: Bool {
        pendingConversionCount > 0 || cards.contains { $0.currencyCode != currencyCode }
    }

    var pendingConversionCount: Int {
        payments.count { $0.isConversionPending(planCurrency: currencyCode) }
    }

    @discardableResult
    func refreshRates(force: Bool = false) async -> Bool {
        if !force, let rates, now.timeIntervalSince(rates.updatedAt) < RateTable.maxAge { return true }
        guard let fresh = try? await ExchangeRateService.fetch() else { return false }
        rates = fresh
        if pendingConversionCount > 0 {
            payments = payments.map { $0.isConversionPending(planCurrency: currencyCode) ? withPlanAmount($0) : $0 }
            persist()
        }
        return true
    }

    // MARK: Import

    @discardableResult
    func importPayments(_ rows: [ImportedRow], into cardID: Card.ID) -> Int {
        let code = card(id: cardID)?.currencyCode ?? currencyCode
        var added = 0
        for row in rows where importable(row, onto: code) && !isLikelyCopy(row, currencyCode: code) {
            let money = Money(minorUnits: row.minorUnits, currencyCode: code)
            let kind: Payment.Kind = row.isMoneyIn ? .moneyIn : .moneyOut
            payments.append(withPlanAmount(Payment(
                kind: kind,
                amount: money,
                category: kind == .moneyIn ? .income : row.category,
                cardID: cardID,
                note: row.note,
                date: row.date
            )))
            added += 1
        }
        persist()
        return added
    }

    func importable(_ row: ImportedRow, onto code: String) -> Bool {
        guard let rowCode = row.currencyCode, !rowCode.isEmpty else { return true }
        return rowCode.caseInsensitiveCompare(code) == .orderedSame
    }

    func isLikelyCopy(_ row: ImportedRow, currencyCode code: String? = nil) -> Bool {
        let code = code ?? currencyCode
        return payments.contains { payment in
            calendar.isDate(payment.date, inSameDayAs: row.date)
                && payment.amount.currencyCode == code
                && payment.amount.minorUnits == row.minorUnits
                && payment.note.localizedCaseInsensitiveCompare(row.note) == .orderedSame
        }
    }
}
