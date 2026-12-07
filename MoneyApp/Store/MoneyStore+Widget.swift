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
            hasPlan: !cards.isEmpty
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
    }
}
