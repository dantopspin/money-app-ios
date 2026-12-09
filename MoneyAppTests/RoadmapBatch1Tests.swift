import Foundation
import Testing
@testable import MoneyApp

@MainActor
struct RoadmapBatch1Tests {
    private var calendar: Calendar {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = .gmt
        return c
    }

    private var now: Date { Date(timeIntervalSince1970: 1_800_000_000) }
    private func gbp(_ units: Int) -> Money { Money(minorUnits: units, currencyCode: "GBP") }

    private func makeStore(cards: [Card], payments: [Payment] = []) -> MoneyStore {
        let plan = SpendingPlan(
            limit: gbp(100_000),
            start: now.addingTimeInterval(-86_400),
            end: now.addingTimeInterval(13 * 86_400),
            rhythm: .monthly,
            cycleOpeningCash: 100_000
        )
        return MoneyStore(
            snapshot: MoneySnapshot(cards: cards, payments: payments, bills: [], plan: plan, checkItems: []),
            now: now,
            calendar: calendar
        )
    }

    // MARK: A. Recurring income scheduling

    @Test func recurringIncomeDoesNotCountUntilConfirmedAndPreventsDuplicates() throws {
        let main = Card(name: "Main", currencyCode: "GBP", tint: .violet, openingBalance: 100_000)
        let store = makeStore(cards: [main])
        let beforeDaily = store.allowance.dailyAmount
        let income = RecurringIncome(
            name: "Salary",
            amount: gbp(200_000),
            cardID: main.id,
            repeats: .monthly,
            nextExpectedDate: now
        )
        #expect(store.saveRecurringIncome(income))
        // Expected income must NOT raise spendable allowance before explicit confirmation.
        #expect(store.allowance.dailyAmount == beforeDaily)
        #expect(store.payments.isEmpty)

        // Explicit confirmation logs real moneyIn, raises balance, and advances nextExpectedDate.
        #expect(store.confirmRecurringIncome(id: income.id, expectedDate: now))
        #expect(store.payments.count == 1)
        #expect(store.payments[0].kind == .moneyIn)
        #expect(store.payments[0].amount == gbp(200_000))
        #expect(store.balance(of: main) == gbp(300_000))
        let updated = try #require(store.recurringIncomes.first(where: { $0.id == income.id }))
        #expect(updated.nextExpectedDate > now)
        #expect(updated.lastConfirmedDate == now)

        // B09: Double-tap / stale expectedDate is rejected, and confirming future salary early is rejected.
        #expect(!store.confirmRecurringIncome(id: income.id, expectedDate: now))
        #expect(!store.confirmRecurringIncome(id: income.id, expectedDate: updated.nextExpectedDate))
        #expect(store.payments.count == 1)

        // Resetting nextExpectedDate back to already-confirmed date still prevents duplicate confirmation.
        store.recurringIncomes[0].nextExpectedDate = now
        #expect(!store.confirmRecurringIncome(id: income.id, expectedDate: now))
        #expect(store.payments.count == 1)

        // Cancelling removes it from active list.
        #expect(store.cancelRecurringIncome(id: income.id))
        #expect(store.activeRecurringIncomes.isEmpty)
    }

    @Test func archiveAndRestoreRollbackOnDurableWriteFailure() {
        let main = Card(name: "Main", currencyCode: "GBP", tint: .violet, openingBalance: 60_000)
        let old = Card(name: "Old", currencyCode: "GBP", tint: .ink, openingBalance: 40_000)
        let plan = SpendingPlan(
            limit: gbp(100_000),
            start: now.addingTimeInterval(-86_400),
            end: now.addingTimeInterval(13 * 86_400),
            rhythm: .monthly,
            cycleOpeningCash: 100_000
        )
        let failing = MoneyStore(
            snapshot: MoneySnapshot(cards: [main, old], payments: [], bills: [], plan: plan, checkItems: [], defaultCardID: old.id),
            now: now,
            calendar: calendar,
            writer: SnapshotWriter(save: { _ in throw CocoaError(.fileWriteNoPermission) }, remove: {})
        )
        #expect(!failing.archiveCard(id: old.id))
        #expect(failing.card(id: old.id)?.isActive == true)
        #expect(failing.defaultCardID == old.id)
        #expect(failing.plan == plan)
    }

    @Test func futureReceiptDateDoesNotAdvanceRecurringIncome() {
        let main = Card(name: "Main", currencyCode: "GBP", tint: .violet, openingBalance: 100_000)
        let store = makeStore(cards: [main])
        let income = RecurringIncome(name: "Salary", amount: gbp(20_000), cardID: main.id, repeats: .monthly, nextExpectedDate: now)
        #expect(store.saveRecurringIncome(income))
        #expect(!store.confirmRecurringIncome(id: income.id, expectedDate: now, receivedDate: now.addingTimeInterval(86_400)))
        #expect(store.payments.isEmpty)
        #expect(store.recurringIncomes.first?.nextExpectedDate == now)
        #expect(store.recurringIncomes.first?.lastConfirmedDate == nil)
    }

    @Test func payoffPresetExcludesArchivedSourceAndDestination() {
        var oldSource = Card(name: "Old source", currencyCode: "GBP", tint: .violet, openingBalance: 20_000)
        oldSource.isArchived = true
        var oldDebt = Card(name: "Old debt", currencyCode: "GBP", tint: .ink, openingBalance: -10_000, isSpendable: false)
        oldDebt.isArchived = true
        let source = Card(name: "Main", currencyCode: "GBP", tint: .violet, openingBalance: 40_000)
        let debt = Card(name: "Debt", currencyCode: "GBP", tint: .ink, openingBalance: -5_000, isSpendable: false)
        let store = makeStore(cards: [oldSource, oldDebt, source, debt])
        #expect(store.creditCardPayoffPreset?.source.id == source.id)
        #expect(store.creditCardPayoffPreset?.destination.id == debt.id)
    }

    // MARK: B. Account archiving

    @Test func archivingPreservesHistoryAndExcludesFromSelection() {
        let main = Card(name: "Main", currencyCode: "GBP", tint: .violet, openingBalance: 60_000)
        let old = Card(name: "Old Bank", currencyCode: "GBP", tint: .ink, openingBalance: 40_000)
        let payment = Payment(amount: gbp(5_000), category: .groceries, cardID: old.id, note: "Past shop", date: now)
        let store = makeStore(cards: [main, old], payments: [payment])
        store.defaultCardID = old.id

        #expect(store.canArchiveCard(id: old.id))
        #expect(store.archiveCard(id: old.id))
        #expect(store.archivedCards.map(\.id) == [old.id])
        #expect(store.activeCards.map(\.id) == [main.id])
        #expect(store.defaultCard?.id == main.id)
        #expect(store.quickLogCards.map(\.id) == [main.id])
        // Historical payment, balance, and net worth remain intact.
        #expect(store.payments.count == 1)
        #expect(store.balance(of: old) == gbp(35_000))
        #expect(store.netWorth.total == 95_000)
        // Cannot archive the last remaining active card.
        #expect(!store.canArchiveCard(id: main.id))
        #expect(!store.archiveCard(id: main.id))

        // Restore brings it back.
        #expect(store.restoreCard(id: old.id))
        #expect(store.activeCards.count == 2)
    }

    @Test func deletingLastActiveAccountIsRefusedEvenWithArchivedAccounts() {
        let main = Card(name: "Main", currencyCode: "GBP", tint: .violet, openingBalance: 60_000)
        var old = Card(name: "Archived", currencyCode: "GBP", tint: .ink, openingBalance: 40_000)
        old.isArchived = true
        let store = makeStore(cards: [main, old])
        let before = store.cards
        store.deleteCard(id: main.id)
        #expect(store.cards == before)
        #expect(store.activeCards.map(\.id) == [main.id])
        store.deleteCard(id: old.id)
        #expect(store.cards.map(\.id) == [main.id])
    }

    @Test func archivedAccountRejectsNewPaymentButKeepsHistoricalEdits() {
        let main = Card(name: "Main", currencyCode: "GBP", tint: .violet, openingBalance: 60_000)
        var old = Card(name: "Archived", currencyCode: "GBP", tint: .ink, openingBalance: 40_000)
        old.isArchived = true
        let existing = Payment(amount: gbp(100), category: .groceries, cardID: old.id, date: now)
        let store = makeStore(cards: [main, old], payments: [existing])
        #expect(!store.save(Payment(amount: gbp(200), category: .groceries, cardID: old.id, date: now)))
        var edited = existing
        edited.note = "Corrected note"
        #expect(store.save(edited))
        #expect(store.payments.count == 1)
        #expect(store.payments.first?.note == "Corrected note")
    }

    // MARK: C. Account reconciliation

    @Test func reconciliationLogsDatedAdjustmentOutsideSpendingTotals() throws {
        let main = Card(name: "Main", currencyCode: "GBP", tint: .violet, openingBalance: 100_000)
        let store = makeStore(cards: [main])
        #expect(store.reconcileAccount(cardID: main.id, actualBalance: gbp(92_500), note: "Bank statement"))
        let updated = try #require(store.card(id: main.id))
        let adjustment = try #require(updated.balanceAdjustments?.last)
        #expect(adjustment.delta == gbp(-7_500))
        #expect(adjustment.recordedBalance == gbp(100_000))
        #expect(adjustment.actualBalance == gbp(92_500))
        #expect(adjustment.note == "Bank statement")
        #expect(store.balance(of: updated) == gbp(92_500))
        #expect(store.payments.isEmpty)
    }

    // MARK: D. Historical exchange rates

    @Test func historicalRatesCacheResolvesPastDateWithoutRevaluingExisting() throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let cacheURL = folder.appending(path: "hist.json")

        let pastDate = now.addingTimeInterval(-10 * 86_400)
        let pastTable = RateTable(base: "USD", rates: ["USD": 1, "GBP": 0.80, "EUR": 0.90], updatedAt: pastDate)
        ExchangeRateService.saveHistoricalTable(pastTable, for: pastDate, calendar: calendar, to: cacheURL)

        let rate = ExchangeRateService.cachedHistoricalRate(for: pastDate, from: "EUR", to: "GBP", calendar: calendar, cacheURL: cacheURL)
        let expected = Decimal(string: "0.80")! / Decimal(string: "0.90")!
        #expect(rate == expected)

        // Unknown far-off date returns nil instead of fabricating a rate.
        let farPast = now.addingTimeInterval(-90 * 86_400)
        #expect(ExchangeRateService.cachedHistoricalRate(for: farPast, from: "EUR", to: "GBP", calendar: calendar, cacheURL: cacheURL) == nil)

        // Existing payment with frozen planRate is never silently revalued.
        let euroCard = Card(name: "Euro", currencyCode: "EUR", tint: .ocean, openingBalance: 10_000)
        let store = makeStore(cards: [euroCard])
        store.rates = RateTable(base: "USD", rates: ["USD": 1, "GBP": 0.50, "EUR": 1.0], updatedAt: now)
        var existing = Payment(amount: Money(minorUnits: 10_000, currencyCode: "EUR"), category: .groceries, cardID: euroCard.id, date: pastDate)
        existing.planRate = Decimal(string: "0.85")!
        existing.planAmount = Money(minorUnits: 8_500, currencyCode: "GBP")
        let preserved = store.withPlanAmount(existing)
        #expect(preserved.planRate == Decimal(string: "0.85")!)
        #expect(preserved.planAmount == Money(minorUnits: 8_500, currencyCode: "GBP"))
    }
}
