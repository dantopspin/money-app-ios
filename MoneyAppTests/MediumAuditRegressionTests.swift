import Foundation
import Testing
@testable import MoneyApp

@MainActor
@Suite("Medium Architecture Audit (M1–M9) Regression Tests")
struct MediumAuditRegressionTests {
    private final class CountingWriter: @unchecked Sendable {
        struct DiskFull: Error {}
        var shouldFail = false
        var writeCount = 0
        var writer: SnapshotWriter {
            SnapshotWriter(
                save: { [self] _ in
                    writeCount += 1
                    if shouldFail { throw DiskFull() }
                },
                remove: {}
            )
        }
    }

    private func makeStore(
        now: Date = Date(timeIntervalSince1970: 1_736_942_400), // 2025-01-15 12:00 UTC
        writer: SnapshotWriter? = nil
    ) -> MoneyStore {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(secondsFromGMT: 0)!
        let start = cal.startOfDay(for: now)
        let payday = cal.date(byAdding: .day, value: 15, to: start)!
        let card = Card(name: "Main", currencyCode: "USD", tint: .violet, openingBalance: 100_000)
        let plan = SpendingPlan(limit: Money(minorUnits: 100_000, currencyCode: "USD"), start: start, end: payday, cycleOpeningCash: 100_000)
        let snapshot = MoneySnapshot(cards: [card], payments: [], bills: [], plan: plan, checkItems: [])
        return MoneyStore(snapshot: snapshot, now: now, calendar: cal, writer: writer)
    }

    @Test("Bulk checklist eligibility matches the actual durable confirmation")
    func bulkChecklistEligibilityAndRollback() {
        let counter = CountingWriter()
        let store = makeStore(writer: counter.writer)
        let card = store.cards[0]
        let amount = Money(minorUnits: 500, currencyCode: card.currencyCode)
        let eligible = CheckItem(amount: amount, merchant: "Coffee", source: .applePay, suggestedCategory: .eatingOut, suggestedCardID: card.id, date: store.now)
        let another = CheckItem(amount: amount, merchant: "Lunch", source: .photo, suggestedCategory: .eatingOut, suggestedCardID: card.id, date: store.now)
        let bank = CheckItem(amount: amount, merchant: "Bank", source: .bankAlert, suggestedCategory: .eatingOut, suggestedCardID: card.id, date: store.now)
        let duplicate = CheckItem(amount: amount, merchant: "Duplicate", source: .applePay, suggestedCategory: .eatingOut, suggestedCardID: card.id, date: store.now, isMaybeDuplicate: true)
        let missing = CheckItem(amount: amount, merchant: "Missing", source: .applePay, suggestedCategory: .eatingOut, suggestedCardID: UUID(), date: store.now)
        let ambiguous = CheckItem(amount: amount, merchant: "Ambiguous", source: .applePay, suggestedCategory: .eatingOut, suggestedCardID: card.id, date: store.now, needsCardSelection: true)
        store.checkItems = [eligible, another, bank, duplicate, missing, ambiguous]
        let beforeItems = store.checkItems
        let beforePayments = store.payments
        let beforeBills = store.bills
        let beforePlan = store.plan

        #expect(store.bulkConfirmableCheckItems.map(\.id) == [eligible.id, another.id])
        counter.writeCount = 0
        counter.shouldFail = true
        let failure = store.confirmAll()
        #expect(failure.failed)
        #expect(failure.updated == 0)
        #expect(counter.writeCount == 1)
        #expect(store.checkItems == beforeItems)
        #expect(store.payments == beforePayments)
        #expect(store.bills == beforeBills)
        #expect(store.plan == beforePlan)

        counter.shouldFail = false
        counter.writeCount = 0
        let success = store.confirmAll()
        #expect(!success.failed)
        #expect(success.updated == 2)
        #expect(success.skipped == 4)
        #expect(counter.writeCount == 1)
        #expect(store.checkItems.map(\.id) == [bank.id, duplicate.id, missing.id, ambiguous.id])
        #expect(store.payments.map(\.id) == [eligible.id, another.id])
        #expect(store.bulkConfirmableCheckItems.isEmpty)
        #expect(store.confirmAll().updated == 0)
        #expect(counter.writeCount == 1)
    }

    @Test("Plan draft saves once, rejects excessive reserves and rolls back all changes on failure")
    func planDraftTransaction() {
        let counter = CountingWriter()
        let store = makeStore(writer: counter.writer)
        let originalPlan = store.plan
        let originalCards = store.cards
        let originalBills = store.bills
        let payday = store.calendar.date(byAdding: .day, value: 3, to: store.plan.end)!
        counter.shouldFail = true
        #expect(!store.commitPlanDraft(payday: payday, rhythm: .monthly, spendable: [:], setAside: 500))
        #expect(store.plan == originalPlan)
        #expect(store.cards == originalCards)
        #expect(store.bills == originalBills)
        #expect(counter.writeCount == 1)
        counter.shouldFail = false
        #expect(!store.commitPlanDraft(payday: payday, rhythm: .monthly, spendable: [:], setAside: Int.max))
        #expect(counter.writeCount == 1)
        #expect(store.plan == originalPlan)
        #expect(store.commitPlanDraft(payday: payday, rhythm: .monthly, spendable: [:], setAside: 500))
        #expect(counter.writeCount == 2)
        #expect(store.plan.setAside == 500)
        #expect(store.plan.end == payday)
    }

    @Test("Hub summaries invalidate when category limits change")
    func planHubCacheInvalidation() {
        let store = makeStore()
        #expect(store.planHubSummary.limitCount == 0)
        #expect(store.saveHubCategoryLimit(.groceries, amount: 500))
        #expect(store.planHubSummary.limitCount == 1)
        #expect(store.saveHubCategoryLimit(.groceries, amount: 0))
        #expect(store.planHubSummary.limitCount == 0)
    }

    @Test("Single checklist confirm and reject roll back when the writer fails")
    func singleChecklistRollback() {
        let counter = CountingWriter()
        let store = makeStore(writer: counter.writer)
        let card = store.cards[0]
        let item = CheckItem(amount: Money(minorUnits: 500, currencyCode: card.currencyCode), merchant: "Coffee", source: .applePay, suggestedCategory: .groceries, suggestedCardID: card.id, date: store.now)
        store.checkItems = [item]
        let plan = store.plan
        let bills = store.bills
        counter.shouldFail = true
        #expect(!store.confirm(item))
        #expect(store.checkItems == [item])
        #expect(store.payments.isEmpty)
        #expect(store.plan == plan)
        #expect(store.bills == bills)
        #expect(!store.reject(item))
        #expect(store.checkItems == [item])
        #expect(counter.writeCount == 2)
        counter.shouldFail = false
        #expect(store.confirm(item))
        #expect(store.checkItems.isEmpty)
        #expect(store.payments.map(\.id) == [item.id])
        #expect(counter.writeCount == 3)
    }

    // MARK: - M1: Rollback does not enqueue redundant write

    @Test("M1: commitImportedPayments rollback invokes SnapshotWriter once and preserves saveError")
    func commitImportedPaymentsRollbackDoesNotEnqueueRedundantWrite() {
        let counter = CountingWriter()
        let store = makeStore(writer: counter.writer)
        let card = store.cards[0]

        counter.shouldFail = true
        let imported = store.importPayments([
            ImportedRow(date: store.now, minorUnits: 1_500, isMoneyIn: false, note: "Market", category: .groceries)
        ], into: card.id)

        #expect(imported == 0)
        #expect(store.payments.isEmpty)
        #expect(counter.writeCount == 1)
        #expect(store.saveError != nil)
    }

    // MARK: - M3: bulkReassignCardDetailed rolls back bills too

    @Test("M3: bulkReassignCardDetailed restores bills and plan on write failure when recurring bills exist")
    func bulkReassignCardRollbackRestoresBills() {
        let counter = CountingWriter()
        let store = makeStore(writer: counter.writer)
        let cardA = store.cards[0]
        let cardB = Card(name: "Backup", currencyCode: "USD", tint: .mint, openingBalance: 50_000)
        store.upsertCard(cardB)

        let payment = Payment(kind: .moneyOut, amount: Money(minorUnits: 2_000, currencyCode: "USD"), category: .groceries, cardID: cardA.id, note: "Shop", date: store.now)
        store.save(payment)
        let priorBills = store.bills
        let priorPlan = store.plan

        counter.shouldFail = true
        let outcome = store.bulkReassignCardDetailed(paymentIDs: [payment.id], to: cardB.id)
        #expect(outcome.updated == 0)
        #expect(store.payments.first?.cardID == cardA.id)
        #expect(store.bills == priorBills)
        #expect(store.plan == priorPlan)
    }

    // MARK: - M5: Typed Payment.Payload sanitizes contradictory combinations

    @Test("M5: Payment.Payload enforces kind-specific invariants and round-trips JSON losslessly")
    func paymentPayloadEnforcesInvariants() throws {
        let cardA = UUID()
        let cardB = UUID()
        let billID = UUID()

        // Contradictory fields passed to legacy init are sanitized by kind.
        let income = Payment(
            kind: .moneyIn,
            amount: Money(minorUnits: 10_000, currencyCode: "USD"),
            category: .income,
            cardID: cardA,
            billID: billID,
            destinationCardID: cardB,
            destinationAmount: Money(minorUnits: 10_000, currencyCode: "USD")
        )
        #expect(income.billID == nil)
        #expect(income.destinationCardID == nil)
        #expect(income.destinationAmount == nil)
        #expect(income.payload == .income)

        let transfer = Payment(
            payload: .transfer(
                destinationCardID: cardB,
                destinationAmount: Money(minorUnits: 5_000, currencyCode: "USD"),
                destinationPlanAmount: nil,
                destinationPlanRate: nil
            ),
            amount: Money(minorUnits: 5_000, currencyCode: "USD"),
            category: .other,
            cardID: cardA
        )
        #expect(transfer.kind == .move)
        #expect(transfer.billID == nil)
        #expect(transfer.destinationCardID == cardB)

        let encoded = try JSONEncoder().encode(transfer)
        let decoded = try JSONDecoder().decode(Payment.self, from: encoded)
        #expect(decoded == transfer)
        #expect(decoded.payload == transfer.payload)
    }

    // MARK: - M9: Batched widget quick-add drain invokes SnapshotWriter.write once

    @Test("M9: Draining 5 widget quick-adds commits once via SnapshotWriter.write")
    func fiveWidgetQuickAddsInvokeWriterOnce() throws {
        let queueDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("koppi-m9-queue-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: queueDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: queueDir) }

        let counter = CountingWriter()
        let store = makeStore(writer: counter.writer)
        let favorite = FavoritePayment(note: "Coffee", amount: Money(minorUnits: 450, currencyCode: "USD"), category: .eatingOut)
        #expect(store.saveFavorite(favorite) == true)

        // Reset write count after setup.
        counter.writeCount = 0

        for idx in 0..<5 {
            let item = PendingWidgetQuickAdd(
                id: UUID(),
                presetID: favorite.id,
                title: "Coffee",
                amountMinorUnits: 450,
                currencyCode: "USD",
                categoryRaw: SpendCategory.eatingOut.rawValue,
                requestedAt: store.now.addingTimeInterval(TimeInterval(-idx * 60))
            )
            PendingWidgetQuickAdd.enqueue(item, in: queueDir)
        }
        #expect(PendingWidgetQuickAdd.loadQueue(in: queueDir).count == 5)

        let drained = store.drainPendingWidgetQuickAdds(in: queueDir, isBiometricLocked: false)
        #expect(drained == 5)
        #expect(store.payments.count == 5)
        #expect(counter.writeCount == 1)
        #expect(PendingWidgetQuickAdd.loadQueue(in: queueDir).isEmpty)
    }

    // MARK: - M9: Indexed suggestCategory & precompiled NaturalLanguageSearchParser

    @Test("M9: AddPaymentModel.suggestCategory uses cached folded index and finds newest match")
    func suggestCategoryUsesCachedIndex() {
        let cardID = UUID()
        let baseDate = Date(timeIntervalSince1970: 1_736_942_400)
        var payments: [Payment] = []
        payments.reserveCapacity(2_000)
        for i in 0..<2_000 {
            payments.append(Payment(
                kind: .moneyOut,
                amount: Money(minorUnits: 500, currencyCode: "USD"),
                category: i == 1_999 ? .groceries : .other,
                cardID: cardID,
                note: i == 1_999 ? "Café Central" : "Expense \(i)",
                date: baseDate.addingTimeInterval(TimeInterval(i * 60))
            ))
        }

        let model = AddPaymentModel(editing: nil, currencyCode: "USD")
        for prefix in ["c", "ca", "caf", "cafe", "cafe ", "cafe central"] {
            model.note = prefix
            model.suggestCategory(from: payments)
        }
        #expect(model.suggestedCategory == .groceries)
        #expect(model.category == .groceries)
    }
}
