import Foundation
import Testing
@testable import MoneyApp

@MainActor
struct UndoTests {
    @Test("Undo after a save removes the payment")
    func undoSave() throws {
        let store = MoneyStore.sample()
        let cardID = try #require(store.cards.first?.id)
        let payment = Payment(amount: Money(minorUnits: 450, currencyCode: store.currencyCode), category: .eatingOut, cardID: cardID, note: "Coffee")
        store.save(payment)
        #expect(store.lastChange == .saved(store.payments.first { $0.id == payment.id }!))
        store.undoLastChange()
        #expect(!store.payments.contains { $0.id == payment.id })
        #expect(store.lastChange == nil)
    }

    @Test("Undo after a delete puts the payment back and marks its bill paid again")
    func undoDelete() throws {
        let store = MoneyStore.sample()
        let bill = try #require(store.bills.first { !$0.isPaid })
        store.markPaid(bill)
        let payment = try #require(store.payments.first { $0.billID == bill.id })
        let countBefore = store.payments.count

        store.delete(payment)
        #expect(store.bills.first { $0.id == bill.id }?.isPaid == false)
        #expect(store.payments.count == countBefore - 1)

        store.undoLastChange()
        #expect(store.payments.count == countBefore)
        #expect(store.bills.first { $0.id == bill.id }?.isPaid == true)
    }

    @Test("Undoing a save doesn't itself offer Undo")
    func undoIsNotUndoable() throws {
        let store = MoneyStore.sample()
        let cardID = try #require(store.cards.first?.id)
        store.save(Payment(amount: Money(minorUnits: 100, currencyCode: store.currencyCode), category: .groceries, cardID: cardID))
        store.undoLastChange()
        #expect(store.lastChange == nil)
    }
}

struct HistoryTokenTests {
    let cardA = UUID()
    let cardB = UUID()

    func payment(_ category: SpendCategory, card: UUID) -> Payment {
        Payment(amount: Money(minorUnits: 100, currencyCode: "GBP"), category: category, cardID: card)
    }

    @Test("Same-kind tokens widen, different kinds narrow")
    func matching() {
        let tokens: [HistoryToken] = [.category(.groceries), .category(.eatingOut), .card(cardA, name: "Everyday")]
        #expect(HistoryToken.matches(payment(.groceries, card: cardA), all: tokens))
        #expect(HistoryToken.matches(payment(.eatingOut, card: cardA), all: tokens))
        #expect(!HistoryToken.matches(payment(.groceries, card: cardB), all: tokens))
        #expect(!HistoryToken.matches(payment(.transport, card: cardA), all: tokens))
    }

    @Test("No tokens matches everything")
    func empty() {
        #expect(HistoryToken.matches(payment(.transport, card: cardB), all: []))
    }
}

@MainActor
struct TransactionInteractionTests {
    @Test func deletingMissingPaymentDoesNotOfferUndo() throws {
        let store = MoneyStore.sample()
        let card = try #require(store.cards.first)
        let absent = Payment(amount: Money(minorUnits: 100, currencyCode: store.currencyCode), category: .groceries, cardID: card.id)
        let count = store.payments.count
        store.delete(absent)
        #expect(store.lastChange == nil)
        #expect(store.payments.count == count)
    }

    @Test func categorySuggestionUsesNewestMatchingKind() throws {
        let card = UUID()
        let now = Date.now
        let model = AddPaymentModel(editing: nil, currencyCode: "GBP")
        model.note = "Market"
        let payments = [
            Payment(amount: Money(minorUnits: 100, currencyCode: "GBP"), category: .groceries, cardID: card, note: "Market", date: now),
            Payment(amount: Money(minorUnits: 100, currencyCode: "GBP"), category: .shopping, cardID: card, note: "Market", date: now.addingTimeInterval(-100)),
            Payment(kind: .moneyIn, amount: Money(minorUnits: 100, currencyCode: "GBP"), category: .income, cardID: card, note: "Market", date: now.addingTimeInterval(100))
        ]
        model.suggestCategory(from: payments)
        #expect(model.suggestedCategory == .groceries)
        model.note = "Unknown"
        model.suggestCategory(from: payments)
        #expect(model.suggestedCategory == nil)
    }
}

@MainActor
struct HistoryCacheTests {
    @Test func historyUpdatesAfterPaymentsAndFiltersChange() throws {
        let store = MoneyStore.sample()
        let card = try #require(store.cards.first)
        let original = store.daySections(matching: "", filter: .all)
        #expect(store.daySections(matching: "", filter: .all) == original)
        let payment = Payment(amount: Money(minorUnits: 123, currencyCode: store.currencyCode), category: .groceries, cardID: card.id, note: "Cache regression fixture", date: store.now)
        store.payments.append(payment)
        #expect(store.daySections(matching: "Cache regression fixture", filter: .all).flatMap(\.payments).map(\.id) == [payment.id])
        #expect(store.daySections(matching: "Cache regression fixture", filter: .moneyIn).isEmpty)
        let before = store.historySpendingByDay[store.startOfToday]?.minorUnits
        store.payments.removeAll { $0.id == payment.id }
        #expect(store.daySections(matching: "Cache regression fixture", filter: .all).isEmpty)
        #expect(store.historySpendingByDay[store.startOfToday]?.minorUnits != before)
    }
}
