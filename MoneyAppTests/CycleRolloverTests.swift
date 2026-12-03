import Foundation
import Testing
@testable import MoneyApp

/// A pay cycle is a cycle. These drive the store across real time, over several
/// paydays, because every other test in this suite pins `now` inside one plan
/// window — which is exactly how a frozen daily number went unnoticed.
@MainActor
struct CycleRolloverTests {
    let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/London") ?? .gmt
        return calendar
    }()

    func date(_ year: Int, _ month: Int, _ day: Int) -> Date {
        calendar.date(from: DateComponents(year: year, month: month, day: day, hour: 9)) ?? .now
    }

    func gbp(_ pence: Int) -> Money { Money(minorUnits: pence, currencyCode: "GBP") }

    /// A card with £1,000 on it, a £300 monthly bill, paid monthly.
    func makeStore(now: Date) -> MoneyStore {
        let card = Card(name: "Everyday", currencyCode: "GBP", tint: .violet, openingBalance: 100_000)
        let start = calendar.startOfDay(for: now)
        let end = calendar.date(byAdding: .day, value: 30, to: start) ?? start
        let plan = SpendingPlan(
            limit: gbp(100_000),
            start: start,
            end: end,
            rhythm: .monthly,
            cycleOpeningCash: 100_000
        )
        let bill = Bill(name: "Rent", amount: gbp(30_000), dueDate: calendar.date(byAdding: .day, value: 5, to: start) ?? start)
        let snapshot = MoneySnapshot(cards: [card], payments: [], bills: [bill], plan: plan, checkItems: [], defaultCardID: card.id)
        return MoneyStore(snapshot: snapshot, now: now, calendar: calendar)
    }

    // MARK: The defect this file exists for

    @Test("The daily number never freezes, and today never falls outside the plan")
    func numberNeverFreezes() {
        let start = date(2026, 1, 1)
        let store = makeStore(now: start)
        let cardID = store.cards[0].id
        var seen: Set<Int> = []

        // Walk 120 days, spending a little each one. Without rollover, every day
        // past the first payday divides by a clamped 1 day and hands back the
        // entire limit — the same figure, for ever, however much is spent.
        for offset in 0..<120 {
            store.now = calendar.date(byAdding: .day, value: offset, to: start) ?? start
            store.rollCyclesIfNeeded()

            #expect(store.plan.contains(store.startOfToday), "Day \(offset): today fell outside the plan")
            #expect(store.daysUntilPayday >= 1)
            #expect(store.daysUntilPayday <= store.plan.days(calendar: calendar))

            let daily = store.allowance.dailyAmount
            #expect(daily <= store.plan.limit.minorUnits, "Day \(offset): a day's share is more than the whole cycle")
            seen.insert(daily)

            store.save(Payment(amount: gbp(500), category: .eatingOut, cardID: cardID, date: store.now))
        }

        // Frozen means one figure repeated. A number that is working moves daily.
        #expect(seen.count > 20, "The daily number took only \(seen.count) values across 120 days")
    }

    @Test("Spending always moves the number, on every day of four cycles")
    func spendingAlwaysCounts() {
        let start = date(2026, 1, 1)
        let store = makeStore(now: start)
        let cardID = store.cards[0].id

        for offset in 0..<120 {
            store.now = calendar.date(byAdding: .day, value: offset, to: start) ?? start
            store.rollCyclesIfNeeded()

            let before = store.allowance.remainingToday
            store.save(Payment(amount: gbp(300), category: .eatingOut, cardID: cardID, date: store.now))
            #expect(store.allowance.remainingToday == before - 300, "Day \(offset): a payment didn't count")
        }
    }

    @Test("Spending still moves the number after a payday has passed")
    func spendingCountsInLaterCycles() {
        let start = date(2026, 1, 1)
        let store = makeStore(now: start)
        let cardID = store.cards[0].id

        // Two paydays in.
        store.now = calendar.date(byAdding: .day, value: 65, to: start) ?? start
        store.rollCyclesIfNeeded()

        let before = store.allowance.remainingToday
        store.save(Payment(amount: gbp(2_000), category: .eatingOut, cardID: cardID, date: store.now))
        let after = store.allowance.remainingToday

        #expect(after == before - 2_000, "A payment after the first payday didn't count")
    }

    @Test("Every cycle that passed while the app was shut is closed, in order")
    func catchesUpAcrossSeveralPaydays() {
        let start = date(2026, 1, 1)
        let store = makeStore(now: start)

        store.now = calendar.date(byAdding: .day, value: 95, to: start) ?? start
        #expect(store.rollCyclesIfNeeded())

        #expect(store.archivedCycles.count == 3)
        #expect(store.plan.contains(store.startOfToday))
        // Archived cycles run back to back with no gap or overlap.
        for (earlier, later) in zip(store.archivedCycles, store.archivedCycles.dropFirst()) {
            #expect(earlier.end == later.start)
        }
        #expect(store.archivedCycles.last?.end == store.plan.start)
    }

    @Test("Rolling does nothing before payday")
    func doesNotRollEarly() {
        let start = date(2026, 1, 1)
        let store = makeStore(now: start)
        store.now = calendar.date(byAdding: .day, value: 29, to: start) ?? start
        #expect(store.rollCyclesIfNeeded() == false)
        #expect(store.archivedCycles.isEmpty)
    }

    // MARK: Bills

    @Test("A repeating bill moves to its next date and is unpaid again")
    func billsAdvanceAndReset() {
        let start = date(2026, 1, 1)
        let store = makeStore(now: start)
        let bill = store.bills[0]
        store.markPaid(bill)
        #expect(store.bills[0].isPaid)

        store.now = calendar.date(byAdding: .day, value: 31, to: start) ?? start
        store.rollCyclesIfNeeded()

        #expect(store.bills.first { $0.id == bill.id }?.isPaid == true)
        let next = store.bills.first { $0.recurringID == bill.id && store.plan.contains($0.dueDate) }
        #expect(next?.isPaid == false)
        #expect(next?.id != bill.id)
    }

    @Test("Bills keep being counted before they happen in every later cycle")
    func billsStillCountAhead() {
        let start = date(2026, 1, 1)
        let store = makeStore(now: start)
        store.now = calendar.date(byAdding: .day, value: 62, to: start) ?? start
        store.rollCyclesIfNeeded()

        let billsAhead = store.bills.filter { store.plan.contains($0.dueDate) && !$0.isPaid }
        #expect(billsAhead.isEmpty == false, "No bill falls in the third cycle")
        // The daily number is lower than it would be if the bill were ignored.
        let withBill = store.allowance.dailyAmount
        let withoutBill = AllowanceCalculator.compute(
            plan: store.plan, payments: store.payments, bills: [], now: store.now, calendar: calendar
        ).dailyAmount
        #expect(withBill < withoutBill)
    }

    @Test("A yearly bill is not dragged forward every cycle")
    func yearlyBillStays() throws {
        let start = date(2026, 1, 1)
        let store = makeStore(now: start)
        let due = calendar.date(byAdding: .day, value: 200, to: start) ?? start
        store.addBill(Bill(name: "Insurance", amount: gbp(12_000), dueDate: due, repeats: .yearly))

        store.now = calendar.date(byAdding: .day, value: 95, to: start) ?? start
        store.rollCyclesIfNeeded()

        let insurance = try #require(store.bills.first { $0.name == "Insurance" })
        #expect(insurance.dueDate == due, "A bill not yet due was moved")
    }

    // MARK: The derived limit

    @Test("The new cycle opens with the cash that is actually there")
    func limitComesFromSpendableCash() {
        let start = date(2026, 1, 1)
        let store = makeStore(now: start)
        let cardID = store.cards[0].id

        // Spend £400 of the £1,000 in the first cycle.
        store.save(Payment(amount: gbp(40_000), category: .groceries, cardID: cardID, date: calendar.date(byAdding: .day, value: 2, to: start) ?? start))

        store.now = calendar.date(byAdding: .day, value: 31, to: start) ?? start
        store.rollCyclesIfNeeded()

        #expect(store.plan.limit.minorUnits == 60_000, "The new cycle didn't open with what was left")
    }

    @Test("Money arriving mid-cycle raises the daily number")
    func incomeRaisesTheLimit() {
        let start = date(2026, 1, 1)
        let store = makeStore(now: start)
        let cardID = store.cards[0].id
        let before = store.plan.limit.minorUnits

        store.save(Payment(kind: .moneyIn, amount: gbp(25_000), category: .income, cardID: cardID, date: store.now))

        #expect(store.plan.limit.minorUnits == before + 25_000, "A refund didn't reach the plan")
    }

    @Test("A card that isn't lived on stays out of the number")
    func unspendableCardsAreExcluded() {
        let start = date(2026, 1, 1)
        let store = makeStore(now: start)
        let savings = Card(name: "Savings", currencyCode: "GBP", tint: .mint, openingBalance: 500_000, isSpendable: false)
        store.upsertCard(savings)

        store.now = calendar.date(byAdding: .day, value: 31, to: start) ?? start
        store.rollCyclesIfNeeded()

        #expect(store.plan.limit.minorUnits == 100_000, "Savings leaked into the daily number")
    }

    @Test("An overdrawn card opens the cycle at nothing, never below")
    func overdrawnOpensAtZero() {
        let start = date(2026, 1, 1)
        let store = makeStore(now: start)
        let cardID = store.cards[0].id
        store.save(Payment(amount: gbp(150_000), category: .shopping, cardID: cardID, date: calendar.date(byAdding: .day, value: 1, to: start) ?? start))

        store.now = calendar.date(byAdding: .day, value: 31, to: start) ?? start
        store.rollCyclesIfNeeded()

        #expect(store.plan.limit.minorUnits == 0)
    }

    // MARK: What the person sees

    @Test("A closed cycle is kept once, to be shown once")
    func summaryIsOfferedThenCleared() {
        let start = date(2026, 1, 1)
        let store = makeStore(now: start)
        store.now = calendar.date(byAdding: .day, value: 31, to: start) ?? start
        store.rollCyclesIfNeeded()

        #expect(store.unseenCycleSummary != nil)
        store.dismissCycleSummary()
        #expect(store.unseenCycleSummary == nil)
    }

    @Test("A cycle nothing happened in reports nothing")
    func emptyCycleIsNotReported() {
        let start = date(2026, 1, 1)
        let card = Card(name: "Everyday", currencyCode: "GBP", tint: .violet, openingBalance: 70_000)
        let startDay = calendar.startOfDay(for: start)
        let end = calendar.date(byAdding: .day, value: 30, to: startDay) ?? startDay
        let plan = SpendingPlan(limit: gbp(70_000), start: startDay, end: end, rhythm: .monthly, cycleOpeningCash: 70_000)
        let store = MoneyStore(
            snapshot: MoneySnapshot(cards: [card], payments: [], bills: [], plan: plan, checkItems: [], defaultCardID: card.id),
            now: start,
            calendar: calendar
        )

        store.now = calendar.date(byAdding: .day, value: 31, to: start) ?? start
        #expect(store.rollCyclesIfNeeded())
        #expect(store.archivedCycles.count == 1, "The cycle is still kept")
        #expect(store.unseenCycleSummary == nil, "Nothing happened, so there is nothing to show")
    }

    @Test("A cycle summary reports what was spent and what was left")
    func summaryAddsUp() throws {
        let start = date(2026, 1, 1)
        let store = makeStore(now: start)
        let cardID = store.cards[0].id
        store.save(Payment(amount: gbp(20_000), category: .groceries, cardID: cardID, date: calendar.date(byAdding: .day, value: 3, to: start) ?? start))

        store.now = calendar.date(byAdding: .day, value: 31, to: start) ?? start
        store.rollCyclesIfNeeded()

        let summary = try #require(store.unseenCycleSummary)
        #expect(summary.spent.minorUnits == 20_000)
        #expect(summary.leftOver.minorUnits == 80_000)
        #expect(summary.isOver == false)
    }

    // MARK: Payday can be changed

    @Test("Changing payday moves the cycle and the daily number with it")
    func paydayIsEditable() {
        let start = date(2026, 1, 1)
        let store = makeStore(now: start)
        let before = store.daysUntilPayday

        let newPayday = calendar.date(byAdding: .day, value: 10, to: start) ?? start
        store.updatePlan(payday: newPayday, rhythm: .everyTwoWeeks)

        #expect(store.daysUntilPayday < before)
        #expect(store.plan.rhythm == .everyTwoWeeks)
        #expect(store.allowance.dailyAmount > 0)
    }

    @Test("Each rhythm rolls to its own next payday")
    func rhythmsRollTheirOwnLength() throws {
        let start = calendar.startOfDay(for: date(2026, 1, 1))
        for (rhythm, expected) in [(PayRhythm.weekly, 7), (.everyTwoWeeks, 14)] {
            let end = calendar.date(byAdding: .day, value: expected, to: start) ?? start
            let plan = SpendingPlan(limit: gbp(10_000), start: start, end: end, rhythm: rhythm, cycleOpeningCash: 10_000)
            let result = try #require(CycleRoller.roll(
                plan: plan, bills: [], payments: [], cards: [],
                now: end, calendar: calendar
            ))
            #expect(result.plan.start == end)
            let days = calendar.dateComponents([.day], from: end, to: result.plan.end).day
            #expect(days == expected, "\(rhythm) rolled \(days ?? -1) days")
        }
    }

    @Test("Varies carries the length of the cycle that just ended")
    func variesKeepsItsLength() throws {
        let start = calendar.startOfDay(for: date(2026, 1, 1))
        let end = calendar.date(byAdding: .day, value: 19, to: start) ?? start
        let plan = SpendingPlan(limit: gbp(10_000), start: start, end: end, rhythm: .changes, cycleOpeningCash: 10_000)
        let result = try #require(CycleRoller.roll(plan: plan, bills: [], payments: [], cards: [], now: end, calendar: calendar))
        let days = calendar.dateComponents([.day], from: end, to: result.plan.end).day
        #expect(days == 19)
    }

    @Test("A plan saved before rhythms existed still rolls")
    func legacyPlanInfersItsRhythm() throws {
        let start = calendar.startOfDay(for: date(2026, 1, 1))
        let end = calendar.date(byAdding: .day, value: 30, to: start) ?? start
        // No rhythm, no opening cash: exactly what is on disk from an older build.
        let plan = SpendingPlan(limit: gbp(200_000), start: start, end: end)
        let result = try #require(CycleRoller.roll(plan: plan, bills: [], payments: [], cards: [], now: end, calendar: calendar))
        #expect(result.plan.rhythm == .monthly)
        #expect(result.plan.start == end)
        #expect(result.plan.end > end)
    }

    @Test("Changing from monthly to fortnightly clears the monthly anchor")
    func nonMonthlyCadenceClearsAnchor() {
        let store = makeStore(now: date(2027, 2, 1))
        store.updatePlan(payday: date(2027, 2, 28), rhythm: .monthly)
        store.plan.monthlyAnchorDay = 31
        store.updatePlan(payday: date(2027, 2, 15), rhythm: .everyTwoWeeks)
        #expect(store.plan.rhythm == .everyTwoWeeks)
        #expect(store.plan.monthlyAnchorDay == nil)
    }

    @Test("Saving an unchanged clamped monthly payday keeps its original anchor")
    func unchangedPaydayKeepsAnchor() {
        let store = makeStore(now: date(2027, 2, 1))
        store.updatePlan(payday: date(2027, 2, 28), rhythm: .monthly)
        store.plan.monthlyAnchorDay = 31
        store.updatePlan(payday: store.plan.end, rhythm: .monthly)
        #expect(store.plan.monthlyAnchorDay == 31)
        store.now = store.plan.end
        #expect(store.rollCyclesIfNeeded())
        #expect(calendar.component(.day, from: store.plan.end) == 31)
    }
}

@MainActor
struct CycleCatchUpRegressionTests {
    @Test func intermediateCycleIncludesIncomeAndLargeHistory() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        let start = try #require(calendar.date(from: DateComponents(year: 2026, month: 1, day: 1)))
        let end = try #require(calendar.date(byAdding: .day, value: 7, to: start))
        let secondIncomeDate = try #require(calendar.date(byAdding: .day, value: 9, to: start))
        let now = try #require(calendar.date(byAdding: .day, value: 15, to: start))
        let card = Card(name: "Cash", currencyCode: "GBP", tint: .violet, openingBalance: 100_000)
        let plan = SpendingPlan(limit: Money(minorUnits: 100_000, currencyCode: "GBP"), start: start, end: end, rhythm: .weekly, cycleOpeningCash: 100_000)
        var payments = (0..<10_000).map { _ in
            Payment(amount: Money(minorUnits: 1, currencyCode: "GBP"), category: .groceries, cardID: card.id, date: start)
        }
        payments.append(Payment(kind: .moneyIn, amount: Money(minorUnits: 20_000, currencyCode: "GBP"), category: .income, cardID: card.id, date: secondIncomeDate))
        let result = try #require(CycleRoller.roll(plan: plan, bills: [], payments: payments, cards: [card], now: now, calendar: calendar))
        #expect(result.archived.count == 2)
        #expect(result.archived.first?.spent.minorUnits == 10_000)
        #expect(result.archived.last?.limit.minorUnits == 110_000)
        #expect(result.plan.limit.minorUnits == 110_000)
    }

    @Test func extremeAllowanceArithmeticDoesNotTrap() {
        #expect(AllowanceCalculator.divideRounded(Int.max - 1, by: Int.max) == 1)
        #expect(AllowanceCalculator.dailyAmount(limit: 0, spentBefore: Int.max, unpaidBills: Int.max, daysLeft: 1) == Int.min)
        let allowance = DailyAllowance(dailyAmount: Int.min, spentToday: 1, daysLeft: 1, tomorrowAmount: nil)
        #expect(allowance.remainingToday == Int.min)
    }
}

@MainActor
struct HistoricalBillRegressionTests {
    @Test func deletingOldBillPaymentDoesNotClearNewPaidMark() throws {
        let store = MoneyStore.sample()
        let bill = try #require(store.bills.first)
        let card = try #require(store.cards.first)
        let oldDate = store.now.addingTimeInterval(-86400 * 30)
        let old = Payment(amount: bill.amount, category: .bills, cardID: card.id, date: oldDate, billID: bill.id)
        store.payments.append(old)
        store.bills[0].paidOn = store.now
        store.delete(old)
        #expect(store.bills[0].paidOn == store.now)
        store.undoLastChange()
        #expect(store.bills[0].paidOn == store.now)
    }
}

@MainActor
struct RecurringOccurrenceTests {
    @Test func monthlyAnchorAndOverdueHistoryArePreserved() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        let jan = try #require(calendar.date(from: DateComponents(year: 2027, month: 1, day: 31)))
        let end = try #require(calendar.date(from: DateComponents(year: 2027, month: 4, day: 1)))
        let bill = Bill(name: "Rent", amount: Money(minorUnits: 1000, currencyCode: "GBP"), dueDate: jan)
        let expanded = CycleRoller.materialize([bill], before: end, calendar: calendar)
        #expect(expanded.count == 4)
        #expect(expanded.map { calendar.component(.day, from: $0.dueDate) } == [31,28,31,30])
        #expect(Set(expanded.map(\.id)).count == 4)
        #expect(expanded.allSatisfy { $0.recurringID == bill.id && !$0.isPaid })
        #expect(CycleRoller.materialize(expanded, before: end, calendar: calendar) == expanded)
    }
    @Test func weeklyBillsReserveEveryOccurrenceIncludingOverdue() throws {
        let calendar = Calendar(identifier: .gregorian)
        let start = calendar.startOfDay(for: .now)
        let end = try #require(calendar.date(byAdding: .day, value: 28, to: start))
        let due = try #require(calendar.date(byAdding: .day, value: -1, to: start))
        let bill = Bill(name: "Weekly", amount: Money(minorUnits: 1000, currencyCode: "GBP"), dueDate: due, repeats: .weekly)
        let plan = SpendingPlan(limit: Money(minorUnits: 28000, currencyCode: "GBP"), start: start, end: end)
        let expanded = CycleRoller.materialize([bill], before: end, calendar: calendar)
        #expect(expanded.filter { $0.dueDate < end }.count == 5)
        let allowance = AllowanceCalculator.compute(plan: plan, payments: [], bills: expanded, now: start, calendar: calendar)
        #expect(allowance.dailyAmount == AllowanceCalculator.divideRounded(23000, by: 28))
    }
}

@MainActor
struct ScheduleManagementTests {
    @Test func stoppingSchedulePreservesOverdueAndPaidOccurrences() throws {
        let store = CycleRolloverTests().makeStore(now: .now)
        let bill = try #require(store.bills.first)
        let old = try #require(store.calendar.date(byAdding: .day, value: -2, to: store.startOfToday))
        store.bills[0].dueDate = old
        #expect(store.stopBillSeries(bill))
        #expect(store.bills.contains { $0.id == bill.id && $0.seriesClosed == true })
        #expect(store.bills.filter { $0.recurringID == bill.id }.count == 1)
        #expect(CycleRoller.materialize(store.bills, before: store.plan.end, calendar: store.calendar) == store.bills)
    }

}
