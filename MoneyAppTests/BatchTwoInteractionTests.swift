import Foundation
import Testing
@testable import MoneyApp

@MainActor
struct BatchTwoInteractionTests {
    @Test("Dismissing a saved-payment accessory does not undo the payment")
    func dismissUndoKeepsPayment() throws {
        let store = MoneyStore.sample()
        let card = try #require(store.cards.first)
        let payment = Payment(amount: Money(minorUnits: 100, currencyCode: card.currencyCode), category: .groceries, cardID: card.id)
        #expect(store.save(payment))
        #expect(store.lastChange != nil)
        store.clearUndo()
        #expect(store.lastChange == nil)
        store.undoLastChange()
        #expect(store.payments.contains { $0.id == payment.id })
    }

    @Test("Drag previews do not write the plan until the final value is committed")
    func splitPreviewThenCommit() {
        let store = MoneyStore.sample()
        let original = store.plan.setAside
        let room = max(0, store.plan.limit.minorUnits - store.billsTotalThisPeriod)
        let step = PlanSplit.step(limit: store.plan.limit.minorUnits, currencyCode: store.currencyCode)
        let final = PlanSplit.setAside(from: original ?? 0, dragged: 50, track: 100, room: room, max: store.maxSetAside, step: step)
        #expect(store.plan.setAside == original)
        store.setAside(final)
        #expect((store.plan.setAside ?? 0) == final)
    }

    @Test("Stopping an upcoming bill series keeps paid history")
    func stopSeriesKeepsPaidHistory() throws {
        let store = MoneyStore.sample()
        let bill = try #require(store.bills.first { store.canMarkPaid($0) })
        #expect(store.markPaid(bill))
        let payment = try #require(store.payments.first { $0.billID == bill.id })
        #expect(store.stopBillSeries(bill))
        #expect(store.payments.contains { $0.id == payment.id })
        #expect(store.bills.contains { $0.id == bill.id && $0.isPaid })
    }
}
