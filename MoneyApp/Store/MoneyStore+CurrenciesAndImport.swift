import Foundation

extension MoneyStore {
    // MARK: Currencies

    /// Today's rate for combined totals. Same currency passes through.
    func toPlanCurrency(_ money: Money) -> Money? {
        money.currencyCode == currencyCode ? money : rates?.convert(money, to: currencyCode)
    }

    /// Fixes the plan-currency amount at the rate appropriate to the payment's date.
    /// Preserves any already-frozen `planRate` so historical valuations are never silently revalued.
    /// For past dates without a frozen rate, checks cached historical rates before falling back to current rates.
    func withPlanAmount(_ payment: Payment, historicalCache: [String: RateTable]? = nil) -> Payment {
        var payment = payment
        guard payment.amount.currencyCode != currencyCode else {
            payment.planAmount = payment.amount
            payment.planRate = nil
            return payment
        }
        let isPastDay = !calendar.isDate(payment.date, inSameDayAs: now) && payment.date < now
        let resolvedRate: Decimal?
        if let frozen = payment.planRate {
            resolvedRate = frozen
        } else if isPastDay,
                  let historical = ExchangeRateService.historicalRate(
                    for: payment.date, from: payment.amount.currencyCode, to: currencyCode,
                    calendar: calendar, cache: historicalCache ?? ExchangeRateService.loadHistoricalCache()
                  ) {
            resolvedRate = historical
        } else {
            resolvedRate = rates?.rate(from: payment.amount.currencyCode, to: currencyCode)
        }
        if let rate = resolvedRate,
           !rate.isNaN, rate > 0,
           let converted = Money.checked(major: payment.amount.decimalValue * rate, currencyCode: currencyCode) {
            payment.planRate = rate
            payment.planAmount = converted
        } else {
            payment.planRate = nil
            payment.planAmount = .zero(currencyCode)
        }
        return payment
    }

    /// Resolves a date-appropriate historical rate asynchronously (cache first, then ECB Frankfurter)
    /// without fabricating rates or modifying existing payments.
    func resolveHistoricalRate(for date: Date, from: String, to: String) async -> Decimal? {
        if from == to { return 1 }
        if let cached = ExchangeRateService.cachedHistoricalRate(for: date, from: from, to: to, calendar: calendar) {
            return cached
        }
        if let fetched = await ExchangeRateService.fetchHistorical(for: date, calendar: calendar),
           let rate = fetched.rate(from: from, to: to) {
            return rate
        }
        return rates?.rate(from: from, to: to)
    }

    /// Rates matter only when some money isn't in the plan's currency.
    var needsRates: Bool {
        pendingConversionCount > 0 || cards.contains { $0.currencyCode != currencyCode } || bills.contains { !$0.isPaid && $0.amount.currencyCode != currencyCode }
    }

    /// Unpaid bills this cycle that can't be counted until rates arrive.
    var pendingBillCount: Int {
        bills.count { !$0.isPaid && $0.dueDate < plan.end && $0.isValuationPending(planCurrency: currencyCode) }
    }

    /// Values bills saved before valuations existed, with the rates already here.
    @discardableResult
    func valueBills() -> Bool {
        var changed = false
        for index in bills.indices where bills[index].isValuationPending(planCurrency: currencyCode) {
            guard let value = toPlanCurrency(bills[index].amount) else { continue }
            bills[index].planValuation = value
            changed = true
        }
        return changed
    }

    var pendingConversionCount: Int {
        let (payments, plan) = (self.payments, self.plan)
        if let cached = pendingConversionCountCache, cached.revision == revision { return cached.value }
        let count = payments.count { $0.isConversionPending(planCurrency: plan.currencyCode) }
        pendingConversionCountCache = (revision, count)
        return count
    }

    @discardableResult
    func repairPendingPayments() -> Bool {
        guard !isWriteBlocked, pendingConversionCount > 0 else { return false }
        let cache = ExchangeRateService.loadHistoricalCache()
        var changed = false
        for index in payments.indices where payments[index].isConversionPending(planCurrency: currencyCode) {
            let updated = withPlanAmount(payments[index], historicalCache: cache)
            if updated.planRate != nil {
                payments[index] = updated
                changed = true
            }
        }
        return changed
    }

    /// Gets fresh rates (at most every 12 hours) and converts any payments that were waiting.
    /// False when a fetch was needed and failed.
    @discardableResult
    func refreshRates(force: Bool = false, fetch: () async throws -> RateTable = ExchangeRateService.fetch) async -> Bool {
        guard !isWriteBlocked else { return false }
        let instant = refreshLiveClock()
        let updatedBills = valueBills()
        if !force, let rates, rates.isValid(at: instant), !rates.isStale(at: instant) {
            if repairPendingPayments() || updatedBills { persist() }
            return true
        }
        if updatedBills { persist() }
        guard !isRefreshingExchangeRates else { return false }
        isRefreshingExchangeRates = true
        defer { isRefreshingExchangeRates = false }
        let fresh: RateTable
        do {
            fresh = try await fetch()
            try Task.checkCancellation()
        } catch {
            if !Task.isCancelled { exchangeRateRefreshFailed = true }
            return false
        }
        guard !isWriteBlocked, fresh.isValid(at: refreshLiveClock()),
              rates.map({ fresh.updatedAt >= $0.updatedAt }) ?? true else {
            exchangeRateRefreshFailed = true
            return false
        }
        exchangeRateRefreshFailed = false
        rates = fresh
        let repairedBills = valueBills()
        let repairPayments = repairPendingPayments()
        let refreshCash = cards.contains { $0.isActive && $0.isSpendable && $0.currencyCode != currencyCode }
            && !(sharing.isActive && !sharing.isOwner)
        if refreshCash {
            refreshOpeningCash()
            clampSetAsideToAvailable()
        }
        if repairPayments || repairedBills || refreshCash { persist() }
        return true
    }

    // MARK: Import

    /// Adds imported payments to a card, skipping ones that look like copies
    /// (same day, amount and note). Returns how many were added.
    @discardableResult
    func importPayments(_ rows: [ImportedRow], into cardID: Card.ID, statementRates: ExchangeRateService.StatementRates? = nil, preserveBalance: Bool = false,
                        review: ImportReview? = nil, choices: [UUID: ImportReview.Choice] = [:]) -> Int {
        refreshTransactionClock()
        // Rows are read in the card's own currency: a statement from a dollar card
        // holds dollars, whatever the plan is in. Stamping the plan's currency on
        // them corrupts the card's balance and misreads the decimals.
        guard !isWriteBlocked, let targetCard = card(id: cardID), targetCard.isActive else { post(.paymentNeedsMatchingCard); return 0 }
        let code = targetCard.currencyCode
        let today = startOfToday
        // A file that names its own currency is read in that currency, so a row
        // in another one can't go on this card without mixing two currencies
        // into one balance. `importable(_:onto:)` is what the sheet counts.
        let batch: ExchangeRateService.StatementRates?
        if code == currencyCode {
            batch = nil
        } else if let statementRates, statementRates.source == code, statementRates.target == currencyCode,
                  statementRates.calendar == calendar {
            batch = statementRates
        } else {
            batch = ExchangeRateService.StatementRates(rows: rows, source: code, target: currencyCode, calendar: calendar)
        }
        var additions: [Payment] = []
        var fresh = newImportRows(rows, currencyCode: code, cardID: cardID)
        var revised: [BalanceAdjustment]?
        if !preserveBalance, review != nil || targetCard.balanceAdjustments?.isEmpty == false {
            let current = ImportReview(card: targetCard, balance: balance(of: targetCard),
                planCurrency: currencyCode, rows: fresh, calendar: calendar, cutoff: effectiveDateCutoff)
            if !current.overlaps.isEmpty || review != nil {
                guard review == current, let resolution = current.resolve(choices) else { return 0 }
                fresh = resolution.additions
                if resolution.adjustments != current.corrections {
                    guard !sharing.isActive else { return 0 }
                    revised = resolution.adjustments
                }
            }
        }
        for row in fresh {
            let money = Money(minorUnits: row.minorUnits, currencyCode: code)
            let kind: Payment.Kind = row.isMoneyIn ? .moneyIn : .moneyOut
            let ruleCategory = MerchantRule.match(note: row.note, kind: kind, rules: merchantRules)
            let candidateCategory = ruleCategory ?? row.category
            var payment = Payment(
                kind: kind,
                amount: money,
                category: categories(isIncome: kind == .moneyIn).contains(candidateCategory) ? candidateCategory : (kind == .moneyIn ? .income : .other),
                cardID: cardID,
                note: row.note,
                date: row.date
            )
            if row.date < today { payment.planRate = batch?.rate(on: row.date) }
            // The batch has already checked the historical cache, including misses.
            additions.append(withPlanAmount(payment, historicalCache: [:]))
        }
        guard !additions.isEmpty else { return 0 }
        do {
            try commitImportedPayments(additions, preservingBalanceOf: preserveBalance ? cardID : nil, revisedAdjustments: revised)
            return additions.count
        } catch {
            saveError = error.localizedDescription
            return 0
        }
    }

    /// Consume one existing occurrence per matching statement row. Repeated
    /// identical purchases in the same file remain distinct.
    func newImportRows(_ rows: [ImportedRow], currencyCode code: String, cardID: Card.ID?) -> [ImportedRow] {
        struct Signature: Hashable {
            let day: Date
            let minorUnits: Int
            let isMoneyIn: Bool
            let note: String
        }
        func key(date: Date, minorUnits: Int, isMoneyIn: Bool, note: String) -> Signature {
            Signature(day: calendar.startOfDay(for: date), minorUnits: minorUnits, isMoneyIn: isMoneyIn,
                      note: note.trimmingCharacters(in: .whitespacesAndNewlines)
                        .folding(options: .caseInsensitive, locale: Locale(identifier: "en_US_POSIX")))
        }
        var counts: [Signature: Int] = [:]
        for payment in payments where (cardID == nil || payment.cardID == cardID) && payment.amount.currencyCode == code && payment.kind != .move {
            counts[key(date: payment.date, minorUnits: payment.amount.minorUnits, isMoneyIn: payment.kind == .moneyIn, note: payment.note), default: 0] += 1
        }
        return rows.filter { row in
            guard importable(row, onto: code), row.minorUnits > 0 else { return false }
            let signature = key(date: row.date, minorUnits: row.minorUnits, isMoneyIn: row.isMoneyIn, note: row.note)
            if let count = counts[signature], count > 0 {
                counts[signature] = count - 1
                return false
            }
            return true
        }
    }

    /// Whether a row belongs on a card in `code`. A row with no currency of its
    /// own takes the card's; one that names a different currency does not fit.
    func importable(_ row: ImportedRow, onto code: String) -> Bool {
        guard let rowCode = row.currencyCode, !rowCode.isEmpty else { return true }
        return rowCode.caseInsensitiveCompare(code) == .orderedSame
    }

    /// `cardID` narrows the match: the same amount and note on a different card
    /// is a second real payment, not a re-import of the first.
    func isLikelyCopy(_ row: ImportedRow, currencyCode code: String? = nil, cardID: Card.ID? = nil) -> Bool {
        let code = code ?? currencyCode
        return payments.contains { payment in
            calendar.isDate(payment.date, inSameDayAs: row.date)
                && (cardID == nil || payment.cardID == cardID)
                && payment.kind == (row.isMoneyIn ? .moneyIn : .moneyOut)
                && payment.amount.currencyCode == code
                && payment.amount.minorUnits == row.minorUnits
                && payment.note.localizedCaseInsensitiveCompare(row.note) == .orderedSame
        }
    }
}
