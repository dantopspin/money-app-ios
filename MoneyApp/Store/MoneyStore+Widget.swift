import Foundation
import WidgetKit

extension MoneyStore {
    var widgetSnapshot: WidgetSnapshot {
        let isPrivacyRedacted = UserDefaults.standard.bool(forKey: AppLock.storageKey)
            || UserDefaults.standard.bool(forKey: "today.maskBalances")
        if isPrivacyRedacted {
            return WidgetSnapshot(
                day: startOfToday,
                currencyCode: currencyCode,
                fractionDigits: CurrencyInfo.fractionDigits(for: currencyCode),
                dailyAmount: 0,
                remainingToday: 0,
                tomorrowAmount: nil,
                tomorrowRemainingPool: nil,
                daysUntilPayday: 0,
                nextBillName: nil,
                nextBillAmount: nil,
                nextBillDue: nil,
                cycleEnd: plan.end,
                isEstimate: false,
                hasPlan: !activeCards.isEmpty,
                goals: [],
                upcomingSubscriptions: [],
                quickAddPresets: [],
                isBiometricLockEnabled: true
            )
        }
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

    /// A built-in category title is presentation, not stable preset identity.
    /// Accept titles from supported UI languages after a language change, while
    /// retaining exact matching for user-authored notes and custom category names.
    func widgetRequestTitleMatches(_ title: String, preset: FavoritePayment) -> Bool {
        if !preset.note.isEmpty { return title == preset.note }
        if title == categoryName(preset.category) { return true }
        guard SpendCategory.allCases.contains(preset.category) else { return false }
        return ["en", "ru", "kk"].contains { language in
            title == categoryName(preset.category, locale: Locale(identifier: language))
        }
    }

    /// Drains any pending interactive quick-add requests through full MoneyStore validation.
    /// - Enforces biometric lock (refuses to drain while locked).
    /// - Validates live preset identity against `favoritePayments`.
    /// - Uses `item.id` as `Payment.id` for crash-safe idempotency.
    /// - Retains failed entries instead of discarding them.
    @discardableResult
    func drainPendingWidgetQuickAdds(
        in directory: URL = PendingWidgetQuickAdd.queueDirectory,
        isBiometricLocked: Bool? = nil
    ) -> Int {
        guard !isWriteBlocked, !sharing.isActive else { return 0 }
        let locked = isBiometricLocked ?? (self === MoneyStore.shared ? AppLock.shared.isLocked : false)
        guard !locked else { return 0 }

        let queued = PendingWidgetQuickAdd.loadQueue(in: directory)
        guard !queued.isEmpty else { return 0 }

        let priorPayments = payments
        let priorPlan = plan
        let priorBills = bills
        var drainedIDs: [UUID] = []
        var alreadyRecordedIDs: [UUID] = []
        var needsOpeningCashRefresh = false

        for item in queued {
            // Crash-safe idempotency: if this exact request was already saved to the ledger, just remove the queue file.
            if payments.contains(where: { $0.id == item.id }) {
                alreadyRecordedIDs.append(item.id)
                continue
            }
            // Validate live preset identity, exact payload, and positive amount.
            guard item.amountMinorUnits > 0,
                  let livePreset = favoritePayments.first(where: { $0.id == item.presetID }),
                  livePreset.amount.currencyCode == item.currencyCode,
                  livePreset.amount.minorUnits == item.amountMinorUnits,
                  livePreset.category.rawValue == item.categoryRaw,
                  widgetRequestTitleMatches(item.title, preset: livePreset),
                  categories(isIncome: false).contains(livePreset.category) else {
                // Never substitute edited preset data or silently discard an unresolved request.
                continue
            }
            let targetCard = defaultCard.flatMap { $0.currencyCode == livePreset.amount.currencyCode ? $0 : nil }
                ?? activeCards.first(where: { $0.isSpendable && $0.currencyCode == livePreset.amount.currencyCode })
                ?? activeCards.first(where: { $0.currencyCode == livePreset.amount.currencyCode })
            guard let card = targetCard else { continue } // Retain entry until a matching active card exists.

            let payment = Payment(
                id: item.id,
                kind: .moneyOut,
                amount: livePreset.amount,
                category: livePreset.category,
                cardID: card.id,
                note: livePreset.note,
                date: item.requestedAt
            )
            guard let validated = validatedPayment(payment) else { continue }

            let valued = withPlanAmount(validated)
            payments.append(valued)
            drainedIDs.append(item.id)
            if valued.date < plan.start {
                needsOpeningCashRefresh = true
            }
        }

        // Remove queue files for items already present in the ledger.
        for id in alreadyRecordedIDs {
            try? PendingWidgetQuickAdd.remove(id: id, in: directory)
        }

        guard !drainedIDs.isEmpty else { return 0 }

        if needsOpeningCashRefresh {
            refreshOpeningCash()
            clampSetAsideToAvailable()
        }

        // Single batched durable commit for all drained quick-add entries.
        if writer == nil {
            persist()
            for id in drainedIDs {
                try? PendingWidgetQuickAdd.remove(id: id, in: directory)
            }
            publishWidgetSnapshot()
            return drainedIDs.count
        } else {
            do {
                try commitDurably()
                for id in drainedIDs {
                    try? PendingWidgetQuickAdd.remove(id: id, in: directory)
                }
                publishWidgetSnapshot()
                return drainedIDs.count
            } catch {
                // Roll back entire batch and retain all queue files intact for retry.
                payments = priorPayments
                plan = priorPlan
                bills = priorBills
                return 0
            }
        }
    }
}
