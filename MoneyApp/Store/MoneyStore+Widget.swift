import Foundation
import WidgetKit

extension MoneyStore {
    var widgetSnapshot: WidgetSnapshot {
        let today = allowance
        let tomorrowStart = calendar.date(byAdding: .day, value: 1, to: startOfToday) ?? startOfToday
        let tomorrow: Int? = tomorrowStart < plan.end
            ? AllowanceCalculator.compute(plan: plan, payments: payments, bills: bills, now: tomorrowStart, calendar: calendar, rates: rates).dailyAmount
            : nil
        let tomorrowPool: Int? = tomorrowStart < plan.end
            ? AllowanceCalculator.remainingPool(plan: plan, payments: payments, bills: bills, now: tomorrowStart, calendar: calendar, rates: rates)
            : nil
        let nextBill = upcomingBills.first
        let goalSummaries: [WidgetSnapshot.GoalSummary] = savingsGoals.compactMap { goal -> WidgetSnapshot.GoalSummary? in
            guard let account = goalAccount(goal) else { return nil }
            let saved = max(0, balance(of: account).minorUnits)
            return WidgetSnapshot.GoalSummary(
                id: goal.id,
                name: goal.name,
                savedMinorUnits: saved,
                targetMinorUnits: goal.target.minorUnits,
                currencyCode: goal.target.currencyCode,
                fractionDigits: CurrencyInfo.fractionDigits(for: goal.target.currencyCode),
                targetDate: goal.deadline
            )
        }
        var seenSeries = Set<UUID>()
        let subscriptionRenewals: [WidgetSnapshot.SubscriptionRenewal] = bills
            .filter { $0.isSubscription == true && !$0.isPaid && $0.seriesClosed != true }
            .sorted { $0.dueDate < $1.dueDate }
            .filter { seenSeries.insert($0.recurringID).inserted }
            .prefix(4)
            .map { bill in
                WidgetSnapshot.SubscriptionRenewal(
                    id: bill.id,
                    name: bill.name,
                    amountMinorUnits: bill.amount.minorUnits,
                    currencyCode: bill.amount.currencyCode,
                    fractionDigits: CurrencyInfo.fractionDigits(for: bill.amount.currencyCode),
                    dueDate: bill.dueDate
                )
            }
        let quickAddPresets: [WidgetSnapshot.QuickAddPreset] = favoritePayments.prefix(3).map { fav in
            WidgetSnapshot.QuickAddPreset(
                id: fav.id,
                title: fav.note.isEmpty ? categoryName(fav.category) : fav.note,
                amountMinorUnits: fav.amount.minorUnits,
                currencyCode: fav.amount.currencyCode,
                fractionDigits: CurrencyInfo.fractionDigits(for: fav.amount.currencyCode),
                categoryRaw: fav.category.rawValue
            )
        }
        return WidgetSnapshot(
            day: startOfToday,
            currencyCode: currencyCode,
            fractionDigits: CurrencyInfo.fractionDigits(for: currencyCode),
            dailyAmount: today.dailyAmount,
            remainingToday: today.remainingToday,
            tomorrowAmount: tomorrow,
            tomorrowRemainingPool: tomorrowPool,
            daysUntilPayday: daysUntilPayday,
            nextBillName: nextBill?.name,
            nextBillAmount: nextBill.flatMap { bill in
                bill.amount.currencyCode == currencyCode ? bill.amount.minorUnits : bill.planValuation?.minorUnits
            },
            nextBillDue: nextBill?.dueDate,
            cycleEnd: plan.end,
            isEstimate: today.isEstimate,
            hasPlan: !activeCards.isEmpty,
            goals: goalSummaries,
            upcomingSubscriptions: subscriptionRenewals,
            quickAddPresets: quickAddPresets,
            isBiometricLockEnabled: UserDefaults.standard.bool(forKey: "appLockEnabled")
        )
    }

    /// Writes the widget's numbers and asks WidgetKit to redraw, only when they changed.
    func publishWidgetSnapshot() {
        guard !isWriteBlocked else { return }
        var snapshot = widgetSnapshot
        if !UserDefaults.standard.bool(forKey: "hasFinishedOnboarding") { snapshot.hasPlan = false }
        guard snapshot != (lastWidgetSnapshot ?? WidgetSnapshot.load()) else { return }
        do {
            try snapshot.save()
        } catch {
            // A failed write is not a published snapshot. Leave the cache alone
            // so a later save can retry, even if the amounts have not changed.
            return
        }
        lastWidgetSnapshot = snapshot
        // Only our widget's timeline: cheaper on WidgetKit's reload budget.
        WidgetCenter.shared.reloadTimelines(ofKind: WidgetSnapshot.widgetKind)
        WidgetCenter.shared.reloadTimelines(ofKind: WidgetSnapshot.goalsWidgetKind)
        WidgetCenter.shared.reloadTimelines(ofKind: WidgetSnapshot.subscriptionsWidgetKind)
        WidgetCenter.shared.reloadTimelines(ofKind: WidgetSnapshot.quickAddWidgetKind)
    }

    /// Drains any pending interactive quick-add requests through full MoneyStore validation.
    @discardableResult
    func drainPendingWidgetQuickAdds(from url: URL = PendingWidgetQuickAdd.queueURL) -> Int {
        guard !isWriteBlocked, !sharing.isActive else { return 0 }
        let queued = PendingWidgetQuickAdd.loadQueue(from: url)
        guard !queued.isEmpty else { return 0 }
        var logged = 0
        for item in queued {
            guard item.amountMinorUnits > 0 else { continue }
            let targetCard = defaultCard.flatMap { $0.currencyCode == item.currencyCode ? $0 : nil }
                ?? activeCards.first(where: { $0.isSpendable && $0.currencyCode == item.currencyCode })
                ?? activeCards.first(where: { $0.currencyCode == item.currencyCode })
            guard let card = targetCard else { continue }
            let category = SpendCategory(rawValue: item.categoryRaw) ?? .other
            let payment = Payment(
                kind: .moneyOut,
                amount: Money(minorUnits: item.amountMinorUnits, currencyCode: item.currencyCode),
                category: category,
                cardID: card.id,
                note: item.title,
                date: item.requestedAt
            )
            if save(payment) { logged += 1 }
        }
        PendingWidgetQuickAdd.clearQueue(at: url)
        if logged > 0 { publishWidgetSnapshot() }
        return logged
    }
}
