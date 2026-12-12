import Foundation
import Testing
@testable import MoneyApp

/// Payments on tracked debt count at purchase. Settlement must not spend them twice.
@MainActor struct PlanBehaviorTests {
    @Test func frozenFXPayoffAndRestart() throws {
        let now = Date(timeIntervalSince1970: 1_736_942_400)
        let calendar = Calendar(identifier: .gregorian)
        let start = calendar.startOfDay(for: now)
        let end = try #require(calendar.date(byAdding: .day, value: 10, to: start))
        func usd(_ v: Int) -> Money { Money(minorUnits: v, currencyCode: "USD") }
        func eur(_ v: Int) -> Money { Money(minorUnits: v, currencyCode: "EUR") }
        let account = Card(name: "Daily", currencyCode: "USD", tint: .violet, openingBalance: 100000)
        let tracked = Card(name: "Credit", currencyCode: "EUR", tint: .mint, openingBalance: -5000, isSpendable: false)
        let plan = SpendingPlan(limit: usd(100000), start: start, end: end, cycleOpeningCash: 100000)
        let expense = Payment(amount: eur(5000), planAmount: usd(5500), category: .other, cardID: tracked.id, date: now)
        let payoff = Payment(kind: .move, amount: usd(11000), category: .other, cardID: account.id, date: now,
                             destinationCardID: tracked.id, destinationAmount: eur(10000))
        let snapshot = MoneySnapshot(cards: [account, tracked], payments: [expense, payoff], bills: [], plan: plan, checkItems: [])
        let data = try JSONEncoder().encode(snapshot)
        let restored = try JSONDecoder().decode(MoneySnapshot.self, from: data)
        #expect(CycleRoller.limit(for: restored.plan, payments: restored.payments, cards: restored.cards) == usd(94500))
        let refund = Payment(kind: .moneyIn, amount: eur(2500), planAmount: usd(2750), category: .refund,
                             cardID: tracked.id, date: now)
        #expect(CycleRoller.limit(for: plan, payments: [expense, refund, payoff], cards: snapshot.cards) == usd(91750))
        var previous = expense
        previous.date = start.addingTimeInterval(-1)
        #expect(CycleRoller.limit(for: plan, payments: [previous, payoff], cards: snapshot.cards) == usd(89000))
    }

    @Test func auditScenarios() throws {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = try #require(TimeZone(secondsFromGMT: 0))
        let today = Date(timeIntervalSince1970: 1_736_942_400)
        let start = cal.startOfDay(for: today)
        let end = try #require(cal.date(byAdding: .day, value: 10, to: start))
        func usd(_ v: Int) -> Money { Money(minorUnits: v, currencyCode: "USD") }
        let main = Card(name: "Daily", currencyCode: "USD", tint: .violet, openingBalance: 100_000)
        let second = Card(name: "Tracked", currencyCode: "USD", tint: .mint, openingBalance: 0, isSpendable: false)
        let plan = SpendingPlan(limit: usd(100_000), start: start, end: end, cycleOpeningCash: 100_000)
        func make() -> MoneyStore {
            MoneyStore(snapshot: MoneySnapshot(cards: [main,second], payments: [], bills: [], plan: plan, checkItems: []), now: today, calendar: cal)
        }
        let s = make()
        let charge = Payment(amount: usd(10000), category: .other, cardID: second.id, date: today)
        try #require(s.save(charge))
        let payoff = Payment(kind: .move, amount: usd(10000), category: .other, cardID: main.id, date: today, destinationCardID: second.id, destinationAmount: usd(10000))
        #expect(s.creditCardPayoffPreset?.destination.id == second.id)
        try #require(s.save(payoff))
        #expect(s.forecast.afterBills == 90000)
        #expect(s.allowance.remainingToday == 0)
        #expect(s.balance(of: main) == usd(90000))
        #expect(s.balance(of: second) == usd(0))
        let missed = make()
        missed.now = try #require(cal.date(byAdding: .day,value: 3,to: today))
        #expect(missed.recoveryCandidate(checks: [:], setup: today.timeIntervalSince1970, later: 0)?.id == main.id)
        let checks = missed.checkDates(missed.recordCheck(main.id, in: Data()))
        #expect(missed.recoveryCandidate(checks: checks, setup: today.timeIntervalSince1970, later: 0) == nil)
        #expect(missed.recoveryCandidate(checks: [:], setup: 0, later: missed.now.timeIntervalSince1970) == nil)
        let projected = missed.reconciliationPreview(cardID: main.id, target: usd(90000), baseline: usd(100000))
        #expect(projected?.remainingToday == 12857)
        #expect(missed.balance(of: main) == usd(100000))
        try #require(missed.reconcileAccount(cardID: main.id, actualBalance: usd(90000)))
        #expect(missed.allowance == projected)
        let row = ImportedRow(date: today, minorUnits: 10000, isMoneyIn: false, note: "Forgotten", category: .other)
        #expect(missed.importPayments([row], into: main.id) == 0)
        #expect(missed.balance(of: missed.cards[0]) == usd(90000))
        func review(_ store: MoneyStore, _ rows: [ImportedRow]) -> ImportReview {
            ImportReview(card: store.cards[0], balance: store.balance(of: store.cards[0]), planCurrency: "USD", rows: rows, calendar: cal, cutoff: store.effectiveDateCutoff)
        }
        let future = ImportedRow(date: end, minorUnits: 500, isMoneyIn: false, note: "Later", category: .other)
        let projectedImport = review(missed, [row, future]).resolve([row.id: .covered])
        #expect(projectedImport?.result == usd(90000))
        #expect(projectedImport?.additions.count == 2)
        let confirmed = review(missed, [row])
        #expect(missed.importPayments([row], into: main.id, review: confirmed, choices: [row.id: .covered]) == 1)
        #expect(missed.balance(of: missed.cards[0]) == usd(90000))
        #expect(missed.allowance.remainingToday == 12857)
        #expect(missed.cards[0].balanceAdjustments?.isEmpty == true)
        #expect(missed.importPayments([row], into: main.id) == 0)
        let annotated = make()
        annotated.now = missed.now
        try #require(annotated.reconcileAccount(cardID: main.id, actualBalance: usd(90000), note: "Statement"))
        let receipt = review(annotated, [row])
        #expect(annotated.importPayments([row], into: main.id, review: receipt, choices: [row.id: .covered]) == 1)
        #expect(annotated.cards[0].balanceAdjustments?.first?.note == "Statement")
        #expect(annotated.cards[0].balanceAdjustments?.first?.delta == usd(0))
        #expect(annotated.forecast.afterBills == 90000)
        let smaller = ImportedRow(date: today, minorUnits: 6000, isMoneyIn: false, note: "Meal", category: .other)
        let residual = make()
        residual.now = missed.now
        try #require(residual.reconcileAccount(cardID: main.id, actualBalance: usd(90000)))
        let both = review(residual, [row, smaller])
        #expect(both.resolve([row.id: .covered, smaller.id: .covered]) == nil)
        #expect(residual.importPayments([row, smaller], into: main.id, review: both, choices: [row.id: .skip, smaller.id: .covered]) == 1)
        #expect(residual.cards[0].balanceAdjustments?.first?.delta == usd(-4000))
        #expect(residual.forecast.afterBills == 90000)
        #expect(residual.importPayments([row], into: main.id, review: confirmed, choices: [row.id: .separate]) == 0)
        let separate = review(residual, [row])
        #expect(residual.importPayments([row], into: main.id, review: separate, choices: [row.id: .separate]) == 1)
        #expect(residual.forecast.afterBills == 80000)
        let ordered = make()
        ordered.now = missed.now
        try #require(ordered.importPayments([row], into: main.id) == 1)
        try #require(ordered.reconcileAccount(cardID: main.id, actualBalance: usd(90000)))
        #expect(ordered.forecast.afterBills == 90000)
        let debt = make()
        var previousDebt = second
        previousDebt.openingBalance = -10000
        try #require(debt.upsertCard(previousDebt))
        try #require(debt.save(payoff))
        #expect(debt.forecast.afterBills == 90000)
        let partial = make()
        try #require(partial.save(charge))
        var half = payoff
        half.amount = usd(5000)
        half.planAmount = usd(5000)
        half.destinationAmount = usd(5000)
        try #require(partial.save(half))
        #expect(partial.forecast.afterBills == 90000)
        let mixed = make()
        try #require(mixed.upsertCard(previousDebt))
        try #require(mixed.save(charge))
        try #require(mixed.save(payoff))
        #expect(mixed.forecast.afterBills == 80000)
        let secondHalf = Payment(kind: .move, amount: usd(5000), category: .other, cardID: main.id, date: today,
                                 destinationCardID: second.id, destinationAmount: usd(5000))
        try #require(mixed.save(secondHalf))
        #expect(mixed.forecast.afterBills == 80000)
        let savings = make()
        try #require(savings.save(payoff))
        #expect(savings.forecast.afterBills == 90000)
        let extra = make()
        try #require(extra.save(charge))
        let over = Payment(kind: .move, amount: usd(15000), category: .other, cardID: main.id, date: today,
                           destinationCardID: second.id, destinationAmount: usd(15000))
        try #require(extra.save(over))
        #expect(extra.forecast.afterBills == 85000)
        extra.undoLastChange()
        #expect(extra.forecast.afterBills == 90000)
        let writer = SnapshotWriter(save: { _ in throw CocoaError(.fileWriteNoPermission) }, remove: {})
        let failure = MoneyStore(snapshot: residual.snapshot, now: missed.now, calendar: cal, writer: writer)
        let last = ImportedRow(date: today, minorUnits: 4000, isMoneyIn: false, note: "Rest", category: .other)
        let failingReview = review(failure, [last])
        #expect(failure.importPayments([last], into: main.id, review: failingReview, choices: [last.id: .covered]) == 0)
        #expect(failure.cards == residual.cards)
        #expect(failure.payments == residual.payments)
        #expect(failure.plan == residual.plan)
    }
}
