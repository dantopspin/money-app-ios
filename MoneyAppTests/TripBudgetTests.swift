import Foundation
import Testing
@testable import MoneyApp

struct TripBudgetTests {
    @Test func groupsCountOnlyExistingExpensesOnce() {
        let card = UUID()
        let payment = Payment(amount: Money(minorUnits: 500, currencyCode: "GBP"), category: .groceries, cardID: card)
        let move = Payment(kind: .move, amount: payment.amount, category: .other, cardID: card)
        let group = TripBudget(name: "Trip", limit: Money(minorUnits: 1000, currencyCode: "GBP"), paymentIDs: [payment.id, move.id, UUID()])
        let summary = group.summary(payments: [payment, payment, move], currency: "GBP")
        #expect(summary.spent == 500)
        #expect(summary.unvalued == 0)
        #expect(group.summary(payments: [], currency: "GBP").spent == 0)
    }
}
