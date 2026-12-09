import Foundation
import Testing
@testable import MoneyApp

@MainActor
struct FinancialCorrectnessTests {
    private var calendar: Calendar {
        var value = Calendar(identifier: .gregorian)
        value.timeZone = .gmt
        return value
    }

    private var start: Date { Date(timeIntervalSince1970: 1_800_000_000) }
    private var now: Date { start.addingTimeInterval(86_400) }
    private var end: Date { start.addingTimeInterval(7 * 86_400) }

    private func gbp(_ units: Int) -> Money { Money(minorUnits: units, currencyCode: "GBP") }
    private func eur(_ units: Int) -> Money { Money(minorUnits: units, currencyCode: "EUR") }
    private func card(_ name: String = "Bank", currency: String = "GBP", balance: Int = 100_000, spendable: Bool = true) -> Card {
        Card(name: name, currencyCode: currency, tint: .violet, openingBalance: balance, isSpendable: spendable)
    }

    private func store(cards: [Card], payments: [Payment] = [], bills: [Bill] = []) -> MoneyStore {
        let plan = SpendingPlan(limit: gbp(100_000), start: start, end: end, rhythm: .weekly, cycleOpeningCash: 100_000)
        let value = MoneyStore(snapshot: MoneySnapshot(cards: cards, payments: payments, bills: bills, plan: plan, checkItems: []), now: now, calendar: calendar)
        value.rates = nil
        return value
    }

    @Test func missingRatesHoldBudgetAndCachedRatesValueObligations() {
        let bank = card(currency: "EUR")
        let value = store(cards: [bank])
        let bill = Bill(name: "Rent", amount: eur(2_000), dueDate: now, repeats: .monthly)
        var payment = Payment(amount: eur(1_000), category: .groceries, cardID: bank.id, date: now)
        payment.planAmount = gbp(0)
        let noRates = AllowanceCalculator.compute(plan: value.plan, payments: [payment], bills: [bill], now: now, calendar: calendar)
        #expect(noRates.isEstimate)
        #expect(noRates.remainingToday <= 0)
        #expect(bill.reservedUnits(in: "GBP", unresolvedHold: 100_000) == 100_000)
        let cached = RateTable(base: "GBP", rates: ["EUR": 2], updatedAt: start)
        let valued = AllowanceCalculator.compute(plan: value.plan, payments: [payment], bills: [bill], now: now, calendar: calendar, rates: cached)
        #expect(!valued.isEstimate)
        #expect(valued.spentToday == 500)
        #expect(valued.dailyAmount == AllowanceCalculator.divideRounded(99_000, by: valued.daysLeft))
    }

    @Test func payoffUpdatesBothLegsWithoutSpending() throws {
        let bank = card()
        let savings = card("Savings", balance: 20_000, spendable: false)
        let credit = card("Credit", balance: -15_000, spendable: false)
        let value = store(cards: [bank, savings, credit])
        let preset = try #require(value.creditCardPayoffPreset)
        #expect(preset.source.id == bank.id)
        #expect(preset.destination.id == credit.id)
        let move = Payment(kind: .move, amount: gbp(10_000), category: .other, cardID: bank.id, date: now, destinationCardID: credit.id, destinationAmount: gbp(10_000))
        let saved = value.save(move)
        #expect(saved)
        #expect(value.balance(of: bank).minorUnits == 90_000)
        #expect(value.balance(of: credit).minorUnits == -5_000)
        #expect(value.payments.filter(\.isSpending).isEmpty)
        #expect(value.plan.limit.minorUnits == 90_000)
    }

    @Test func rolloverIncomeCanBeLoggedOnce() throws {
        let bank = card()
        let income = Payment(kind: .moneyIn, amount: gbp(25_000), category: .income, cardID: bank.id, date: now)
        let value = store(cards: [bank], payments: [income])
        value.now = end.addingTimeInterval(86_400)
        let rolled = value.rollCyclesIfNeeded()
        #expect(rolled)
        #expect(value.paydayIncomeSuggestion == gbp(25_000))
        let eligible = try #require(value.paydayIncomeCard)
        let logged = value.logPaydayIncome(cardID: eligible.id, amount: gbp(25_000))
        #expect(logged)
        #expect(value.paydayIncomeSuggestion == nil)
        let repeated = value.logPaydayIncome(cardID: eligible.id, amount: gbp(25_000))
        #expect(!repeated)
    }

    @Test func paydayMissingCardAndDismissalPersist() throws {
        let bank = card()
        let income = Payment(kind: .moneyIn, amount: gbp(25_000), category: .income, cardID: bank.id, date: now)
        let value = store(cards: [bank], payments: [income])
        value.now = end.addingTimeInterval(86_400)
        let rolled = value.rollCyclesIfNeeded()
        #expect(rolled)
        let foreign = card("Euro", currency: "EUR")
        value.cards = [foreign]
        #expect(value.paydayIncomeCard == nil)
        let logged = value.logPaydayIncome(cardID: foreign.id, amount: gbp(25_000))
        #expect(!logged)
        value.dismissPaydayIncomeSuggestion()
        let data = try JSONEncoder().encode(value.snapshot)
        let restored = try JSONDecoder().decode(MoneySnapshot.self, from: data)
        #expect(restored.plan.pendingPaydayIncome == nil)
    }

    @Test func datedCorrectionCarriesAcrossRollover() throws {
        let bank = card()
        let value = store(cards: [bank])
        let corrected = value.setBankBalance(cardID: bank.id, balance: gbp(80_000))
        #expect(corrected)
        let updated = try #require(value.card(id: bank.id))
        #expect(updated.openingBalance == 100_000)
        #expect(updated.balanceAdjustments?.count == 1)
        #expect(value.balance(of: updated) == gbp(80_000))
        #expect(value.plan.limit == gbp(80_000))
        #expect(value.payments.isEmpty)
        value.now = end.addingTimeInterval(86_400)
        let rolled = value.rollCyclesIfNeeded()
        #expect(rolled)
        #expect(value.plan.limit == gbp(80_000))
        #expect(value.archivedCycles.last?.spent == gbp(0))
    }

    @Test func exactBillMatchAndUndo() throws {
        let bank = card()
        let bill = Bill(name: "Rent", amount: gbp(10_000), dueDate: now, repeats: .monthly)
        let value = store(cards: [bank], bills: [bill])
        let before = value.allowance.remainingToday
        let expense = Payment(amount: bill.amount, category: .bills, cardID: bank.id, date: now)
        let wrong = Payment(amount: eur(10_000), category: .bills, cardID: bank.id, date: now)
        #expect(value.matchingBills(for: wrong).isEmpty)
        #expect(value.matchingBills(for: expense).map(\.id) == [bill.id])
        let saved = value.saveMatchingBill(expense, billID: bill.id)
        #expect(saved)
        #expect(value.payments.first?.billID == bill.id)
        #expect(value.allowance.remainingToday == before)
        value.undoLastChange()
        #expect(value.payments.isEmpty)
        #expect(value.bills.first(where: { $0.id == bill.id })?.isPaid == false)
        #expect(value.allowance.remainingToday == before)
    }

    @Test func currentVersionDiskRoundTripAndLegacySevenDecode() throws {
        let bank = card()
        let value = store(cards: [bank])
        let corrected = value.setBankBalance(cardID: bank.id, balance: gbp(90_000))
        #expect(corrected)
        value.plan.pendingPaydayIncome = gbp(12_000)
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        try value.snapshot.save(in: folder)
        guard case .loaded(let restored) = MoneySnapshot.load(from: folder) else {
            Issue.record("Current snapshot failed to reload")
            return
        }
        #expect(restored.version == MoneySnapshot.currentVersion)
        #expect(restored.cards == value.cards)
        #expect(restored.plan == value.plan)
        let payment = Payment(amount: gbp(500), category: .groceries, cardID: bank.id, date: now)
        let legacy = MoneySnapshot(version: 7, cards: [bank], payments: [payment], bills: [], plan: SpendingPlan(limit: gbp(100_000), start: start, end: end), checkItems: [])
        let oldData = try JSONEncoder().encode(legacy)
        let decoded = try JSONDecoder().decode(MoneySnapshot.self, from: oldData)
        #expect(decoded.version == 7)
        #expect(decoded.cards == legacy.cards)
        #expect(decoded.payments == legacy.payments)
        #expect(decoded.plan == legacy.plan)
    }

    @Test func legacyWidgetAndEstimateRoundTrip() throws {
        var snapshot = WidgetSnapshot.placeholder
        snapshot.isEstimate = nil
        let oldData = try JSONEncoder().encode(snapshot)
        let old = try JSONDecoder().decode(WidgetSnapshot.self, from: oldData)
        #expect(old.isEstimate == nil)
        #expect(old.remainingToday == snapshot.remainingToday)
        snapshot.isEstimate = true
        let newData = try JSONEncoder().encode(snapshot)
        let restored = try JSONDecoder().decode(WidgetSnapshot.self, from: newData)
        #expect(restored == snapshot)
    }
}
