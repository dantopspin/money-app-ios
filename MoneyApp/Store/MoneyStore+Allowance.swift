import Foundation

extension MoneyStore {
    // MARK: Pay cycles

    @discardableResult
    func rollCyclesIfNeeded() -> Bool {
        guard !isWriteBlocked else { return false }
        let currencyCode = self.currencyCode
        let rates = self.rates
        guard let result = CycleRoller.roll(
            plan: plan,
            bills: bills,
            payments: payments,
            cards: cards,
            now: now,
            calendar: calendar,
            convert: { rates?.convert($0, to: currencyCode) }
        ) else { return false }

        plan = result.plan
        bills = result.bills
        archivedCycles.append(contentsOf: result.archived)
        if archivedCycles.count > 24 {
            archivedCycles.removeFirst(archivedCycles.count - 24)
        }
        unseenCycleSummary = result.archived.last.flatMap { summary in
            summary.spent.minorUnits != 0 || summary.billsDue > 0 ? summary : nil
        }
        persist()
        return true
    }

    func dismissCycleSummary() {
        guard unseenCycleSummary != nil else { return }
        unseenCycleSummary = nil
        persist()
    }

    func syncDerivedLimit() {
        guard let derived = CycleRoller.limit(for: plan, payments: payments, cards: cards) else { return }
        guard derived != plan.limit else { return }
        plan.limit = derived
    }

    func updatePlan(payday: Date, rhythm: PayRhythm) {
        let end = max(calendar.startOfDay(for: payday), calendar.date(byAdding: .day, value: 1, to: startOfToday) ?? startOfToday)
        plan.end = end
        plan.rhythm = rhythm
        refreshOpeningCash()
        let clamped = min(plan.setAside ?? 0, maxSetAside)
        plan.setAside = clamped == 0 ? nil : clamped
        persist()
    }

    func refreshOpeningCash() {
        guard plan.cycleOpeningCash != nil else { return }
        let currencyCode = self.currencyCode
        let rates = self.rates
        plan.cycleOpeningCash = CycleRoller.spendableCash(
            at: plan.start,
            cards: cards,
            payments: payments,
            currencyCode: currencyCode,
            convert: { rates?.convert($0, to: currencyCode) }
        )
    }

    // MARK: Derived numbers

    var currencyCode: String { plan.currencyCode }

    var defaultCard: Card? {
        if let defaultCardID, let chosen = card(id: defaultCardID) { return chosen }
        return cards.first(where: \.isSpendable) ?? cards.first
    }

    var spendableCash: Money {
        let currencyCode = self.currencyCode
        let rates = self.rates
        let tomorrow = calendar.date(byAdding: .day, value: 1, to: startOfToday) ?? now
        let value = CycleRoller.spendableCash(
            at: tomorrow,
            cards: cards,
            payments: payments,
            currencyCode: currencyCode,
            convert: { rates?.convert($0, to: currencyCode) }
        )
        return Money(minorUnits: value, currencyCode: currencyCode)
    }

    var allowance: DailyAllowance {
        let (plan, payments, bills, now, calendar) = (self.plan, self.payments, self.bills, self.now, self.calendar)
        if let cached = allowanceCache, cached.revision == revision { return cached.value }
        let value = AllowanceCalculator.compute(plan: plan, payments: payments, bills: bills, now: now, calendar: calendar)
        allowanceCache = (revision, value)
        return value
    }

    var forecast: PaydayForecast {
        let (plan, payments, bills, now, calendar) = (self.plan, self.payments, self.bills, self.now, self.calendar)
        if let cached = forecastCache, cached.revision == revision { return cached.value }
        let value = PaydayForecast.compute(plan: plan, payments: payments, bills: bills, now: now, calendar: calendar)
        forecastCache = (revision, value)
        return value
    }

    var startOfToday: Date { calendar.startOfDay(for: now) }

    var daysUntilPayday: Int {
        AllowanceCalculator.daysLeft(from: startOfToday, to: plan.end, calendar: calendar)
    }

    var upcomingBills: [Bill] {
        Array(bills.filter { !$0.isPaid && $0.dueDate >= startOfToday }.sorted { $0.dueDate < $1.dueDate }.prefix(3))
    }

    var billsThisPeriod: [Bill] {
        bills.filter { plan.contains($0.dueDate) }.sorted { $0.dueDate < $1.dueDate }
    }

    func todaysPayments(for filter: CardFilter) -> [Payment] {
        payments
            .filter { calendar.isDate($0.date, inSameDayAs: now) && filter.includes($0) }
            .sorted { $0.date > $1.date }
    }

    var billsTotalThisPeriod: Int {
        billsThisPeriod.map(\.amount.minorUnits).clampedSum
    }

    var maxSetAside: Int {
        let everyday = payments.filter { plan.contains($0.date) && $0.isSpending && $0.isEveryday }.sum
        return max(0, plan.limit.minorUnits.subtractingClamped(billsTotalThisPeriod).subtractingClamped(everyday))
    }

    func spent(on category: SpendCategory) -> Int {
        payments.filter { plan.contains($0.date) && $0.isSpending && $0.category == category }.sum
    }

    func balance(of card: Card) -> Money {
        let movement = paymentMovements[card.id] ?? 0
        return Money(minorUnits: card.openingBalance.addingClamped(movement), currencyCode: card.currencyCode)
    }

    private var paymentMovements: [Card.ID: Int] {
        let payments = self.payments
        _ = self.cards
        if let cached = balancesCache, cached.revision == revision { return cached.value }
        var totals: [Card.ID: Int] = [:]
        for payment in payments {
            let signed = payment.kind == .moneyIn ? payment.amount.minorUnits : -payment.amount.minorUnits
            totals[payment.cardID] = (totals[payment.cardID] ?? 0).addingClamped(signed)
        }
        balancesCache = (revision, totals)
        return totals
    }

    var cardSummaries: [CardSummary] {
        var total = 0
        var convertedAny = false
        var missing = 0
        for card in cards where card.isSpendable {
            let balance = balance(of: card)
            if card.currencyCode == currencyCode {
                total = total.addingClamped(max(0, balance.minorUnits))
            } else if let converted = toPlanCurrency(balance) {
                total = total.addingClamped(max(0, converted.minorUnits))
                convertedAny = true
            } else {
                missing += 1
            }
        }
        let trackedCount = cards.count { !$0.isSpendable }
        let owingCount = cards.count { $0.isSpendable && balance(of: $0).isNegative }
        let caption: String? = if missing > 0 {
            inflected("^[\(missing) card](inflect: true) waiting for rates")
        } else if owingCount > 0 {
            inflected("What you owe on ^[\(owingCount) card](inflect: true) isn't taken off")
        } else if trackedCount > 0 {
            inflected("^[\(trackedCount) card](inflect: true) tracked but not counted")
        } else if convertedAny {
            String(localized: "Across your cards, at today's rate")
        } else {
            String(localized: "Across the cards you live on")
        }
        let all = CardSummary(
            id: .all,
            name: String(localized: "To spend"),
            balance: Money(minorUnits: total, currencyCode: currencyCode),
            tint: .ink,
            lastFour: nil,
            caption: caption
        )
        return [all] + cards.map { card in
            CardSummary(
                id: .card(card.id),
                name: card.name,
                balance: balance(of: card),
                tint: card.tint,
                lastFour: card.lastFour,
                caption: cardCaption(for: card)
            )
        }
    }

    func card(id: Card.ID) -> Card? {
        cards.first { $0.id == id }
    }

    private func cardCaption(for card: Card) -> String? {
        if !card.isSpendable { return String(localized: "Tracked, not spent from") }
        if balance(of: card).isNegative { return String(localized: "Money you owe") }
        return nil
    }
}
