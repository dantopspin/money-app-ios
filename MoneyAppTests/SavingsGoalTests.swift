import Foundation
import Testing
@testable import MoneyApp

@MainActor
struct SavingsGoalTests {
    private func fixture() -> (MoneyStore, Card) {
        let card = Card(name: "Savings", currencyCode: "GBP", tint: .violet, openingBalance: 2500, isSpendable: false)
        var snapshot = MoneySnapshot.empty(currencyCode: "GBP", now: .now, calendar: .current)
        snapshot.cards = [Card(name: "Daily", currencyCode: "GBP", tint: .ink, openingBalance: 10000), card]
        return (MoneyStore(snapshot: snapshot), card)
    }

    @Test func goalsDoNotChangeLedgerAndCannotShareAccount() throws {
        let (store, card) = fixture()
        let goal = SavingsGoal(cardID: card.id, name: "Trip", target: Money(minorUnits: 5000, currencyCode: "GBP"))
        let before = store.snapshot
        #expect(store.saveGoal(goal))
        #expect(!store.saveGoal(SavingsGoal(cardID: card.id, name: "Other", target: goal.target)))
        #expect(store.cards == before.cards)
        #expect(store.payments == before.payments)
        #expect(store.plan.limit == before.plan.limit)
        #expect(goal.progress(balance: store.balance(of: card)) == 0.5)
        let decoded = try JSONDecoder().decode(MoneySnapshot.self, from: JSONEncoder().encode(store.snapshot))
        #expect(decoded.savingsGoals == [goal])
        #expect(store.deleteGoal(id: goal.id))
        #expect(store.cards == before.cards)
        #expect(store.payments == before.payments)
    }

    @Test func progressBoundariesAndInvalidCurrency() {
        let goal = SavingsGoal(cardID: UUID(), name: "Trip", target: Money(minorUnits: 100, currencyCode: "GBP"))
        for amount in [Int.min, -1, 0, 50, 100, 101, Int.max] {
            let balance = Money(minorUnits: amount, currencyCode: "GBP")
            #expect(goal.progress(balance: balance) == Double(min(max(0, amount), 100)) / 100)
            #expect(goal.isComplete(balance: balance) == (amount >= 100))
        }
        #expect(goal.progress(balance: Money(minorUnits: 100, currencyCode: "USD")) == nil)
    }

    @Test func invalidAccountsAndDeletedAccounts() throws {
        let (store, card) = fixture()
        let goal = SavingsGoal(cardID: card.id, name: "Trip", target: Money(minorUnits: 5000, currencyCode: "GBP"))
        #expect(store.saveGoal(goal))
        store.setSpendable(true, forCardID: card.id)
        #expect(store.goalAccount(goal) == nil)
        #expect(!store.saveGoal(goal))
        store.deleteCard(id: card.id)
        #expect(store.goalAccount(goal) == nil)
        #expect(store.savingsGoals == [goal])
        try store.deleteAll()
        #expect(store.savingsGoals.isEmpty)
    }

    @Test func legacySnapshotDefaultsAndStress() throws {
        let (store, card) = fixture()
        var json = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(store.snapshot)) as? [String: Any])
        json["version"] = 8
        json.removeValue(forKey: "savingsGoals")
        let old = try JSONDecoder().decode(MoneySnapshot.self, from: JSONSerialization.data(withJSONObject: json))
        #expect(old.savingsGoals.isEmpty)
        for index in 1...500 {
            let goal = SavingsGoal(cardID: card.id, name: "Goal", target: Money(minorUnits: index, currencyCode: "GBP"))
            #expect(store.saveGoal(goal))
            #expect(store.savingsGoals.count == 1)
            #expect(store.deleteGoal(id: goal.id))
        }
        #expect(store.balance(of: card).minorUnits == 2500)
    }
}

extension SavingsGoalTests {
    @Test func goalMovesConserveBalancesAndUndo() throws {
        let (store, card) = fixture()
        let daily = try #require(store.cards.first(where: { $0.isSpendable }))
        let goal = SavingsGoal(cardID: card.id, name: "Trip", target: Money(minorUnits: 5000, currencyCode: "GBP"))
        #expect(store.saveGoal(goal))
        let amount = Money(minorUnits: 1000, currencyCode: "GBP")
        let netBefore = store.netWorth.total
        #expect(store.moveGoalMoney(goalID: goal.id, otherCardID: daily.id, amount: amount, withdrawing: false))
        #expect(store.balance(of: card).minorUnits == 3500)
        #expect(store.balance(of: daily).minorUnits == 9000)
        #expect(store.netWorth.total == netBefore)
        #expect(store.payments.last?.kind == .move)
        #expect(store.payments.allSatisfy { !$0.isSpending })
        store.undoLastChange()
        #expect(store.balance(of: card).minorUnits == 2500)
        #expect(store.moveGoalMoney(goalID: goal.id, otherCardID: daily.id, amount: amount, withdrawing: true))
        #expect(store.balance(of: card).minorUnits == 1500)
        #expect(store.balance(of: daily).minorUnits == 11000)
        #expect(store.netWorth.total == netBefore)
        #expect(!store.moveGoalMoney(goalID: goal.id, otherCardID: daily.id, amount: Money(minorUnits: 1501, currencyCode: "GBP"), withdrawing: true))
        #expect(!store.moveGoalMoney(goalID: goal.id, otherCardID: daily.id, amount: Money(minorUnits: 100, currencyCode: "USD"), withdrawing: false))
        #expect(!store.moveGoalMoney(goalID: goal.id, otherCardID: card.id, amount: amount, withdrawing: false))
        #expect(store.payments.count == 1)
    }
}
