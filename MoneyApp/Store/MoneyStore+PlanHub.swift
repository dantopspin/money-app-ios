import Foundation

struct PlanHubSummary {
    let worth: NetWorth
    let usesForeignCurrency: Bool
    let activeGoals: Int
    let subscriptions: SubscriptionSummary
    let unpaidBills: Int
    let recurringCount: Int
    let openDebts: Int
    let limitCount: Int
}

extension MoneyStore {
    var planHubSummary: PlanHubSummary {
        // Register observable dependencies even on cache hits.
        let (cards, payments, bills, plan, rates, now, calendar) =
            (self.cards, self.payments, self.bills, self.plan, self.rates, self.now, self.calendar)
        let (goals, debts, things, incomes) = (savingsGoals, self.debts, self.things, recurringIncomes)
        _ = payments
        _ = incomes
        if let cached = planHubCache, cached.revision == revision, cached.persistence == persistenceRevision {
            return cached.value
        }
        let value = PlanHubSummary(
            worth: netWorth,
            usesForeignCurrency: cards.contains { $0.currencyCode != currencyCode }
                || things.contains { $0.value.currencyCode != currencyCode }
                || debts.contains { $0.isOpen && $0.amount.currencyCode != currencyCode },
            activeGoals: goals.filter { goal in
                guard let card = goalAccount(goal), card.isActive else { return false }
                return goal.progress(balance: balance(of: card)) != nil && !goal.isComplete(balance: balance(of: card))
            }.count,
            subscriptions: SubscriptionSummary(bills: bills, today: calendar.startOfDay(for: now), currencyCode: currencyCode, rates: rates, calendar: calendar),
            unpaidBills: billsThisPeriod.filter { !$0.isPaid && $0.seriesClosed != true }.count,
            recurringCount: activeRecurringIncomes.count,
            openDebts: debts.filter(\.isOpen).count,
            limitCount: plan.categoryLimits.count
        )
        planHubCache = (revision, persistenceRevision, value)
        return value
    }

    @discardableResult
    func saveHubCategoryLimit(_ category: SpendCategory, amount: Int) -> Bool {
        guard !isWriteBlocked, amount >= 0, categories(isIncome: false).contains(category) else { return false }
        let previous = plan
        let previousBills = bills
        plan.categoryLimits[category] = amount == 0 ? nil : amount
        if writer == nil { persist(); return true }
        do { try commitDurably(); return true }
        catch { plan = previous; bills = previousBills; return false }
    }
}
