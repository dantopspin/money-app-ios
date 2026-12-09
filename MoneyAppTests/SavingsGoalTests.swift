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
        // Goal-linked tracked accounts cannot silently be flipped to spendable.
        store.setSpendable(true, forCardID: card.id)
        #expect(store.card(id: card.id)?.isSpendable == false)
        #expect(store.goalAccount(goal)?.id == card.id)
        // Deleting the account cleans up its linked savings goal rather than orphaning it.
        #expect(store.deleteCard(id: card.id))
        #expect(store.goalAccount(goal) == nil)
        #expect(store.savingsGoals.isEmpty)
        // Legacy snapshots with an orphaned goal still resolve goalAccount to nil safely.
        var orphanedSnapshot = store.snapshot
        orphanedSnapshot.savingsGoals = [goal]
        let loaded = MoneyStore(snapshot: orphanedSnapshot)
        #expect(loaded.goalAccount(goal) == nil)
        try loaded.deleteAll()
        #expect(loaded.savingsGoals.isEmpty)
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

extension SavingsGoalTests {
    @Test func migrationVersionsAndBackupRefusal() throws {
        let (store, card) = fixture()
        let goal = SavingsGoal(cardID: card.id, name: "Trip", target: Money(minorUnits: 5000, currencyCode: "GBP"))
        #expect(store.saveGoal(goal))
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        let original = try encoder.encode(store.snapshot)
        let current = try JSONDecoder().decode(MoneySnapshot.self, from: original)
        #expect(try encoder.encode(current) == original)
        #expect(current.version == MoneySnapshot.currentVersion)
        var json = try #require(JSONSerialization.jsonObject(with: original) as? [String: Any])
        json.removeValue(forKey: "savingsGoals")
        for version in [0, 7, 8] {
            if version == 0 { json.removeValue(forKey: "version") } else { json["version"] = version }
            let decoded = try JSONDecoder().decode(MoneySnapshot.self, from: JSONSerialization.data(withJSONObject: json))
            #expect(decoded.version == version)
            #expect(decoded.savingsGoals.isEmpty)
            #expect(decoded.cards == current.cards)
            #expect(decoded.plan == current.plan)
        }
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        try original.write(to: folder.appending(path: "money-backup.json"))
        try Data("invalid".utf8).write(to: folder.appending(path: "money.json"))
        guard case .loaded(let recovered) = MoneySnapshot.load(from: folder) else {
            Issue.record("Backup did not recover")
            return
        }
        #expect(try encoder.encode(recovered) == original)
        let futureVersion = MoneySnapshot.currentVersion + 1
        json["version"] = futureVersion
        let newer = try JSONSerialization.data(withJSONObject: json)
        try newer.write(to: folder.appending(path: "money.json"))
        guard case .tooNew(let version) = MoneySnapshot.load(from: folder) else {
            Issue.record("Newer snapshot was not refused")
            return
        }
        #expect(version == futureVersion)
        #expect(try Data(contentsOf: folder.appending(path: "money.json")) == newer)
    }

    @Test func invalidMetadataStaysStoredButInactive() {
        let (store, card) = fixture()
        var snapshot = store.snapshot
        let goal = SavingsGoal(cardID: card.id, name: "Trip", target: Money(minorUnits: 5000, currencyCode: "GBP"))
        snapshot.savingsGoals = [goal, goal, SavingsGoal(cardID: card.id, name: "Invalid", target: .zero("GBP"))]
        let loaded = MoneyStore(snapshot: snapshot)
        #expect(loaded.savingsGoals == snapshot.savingsGoals)
        #expect(loaded.savingsGoals.allSatisfy { loaded.goalAccount($0) == nil })
        let huge = SavingsGoal(cardID: card.id, name: "Large", target: Money(minorUnits: Int.max, currencyCode: "GBP"))
        let almost = Money(minorUnits: Int.max - 1, currencyCode: "GBP")
        #expect(huge.progress(balance: almost) == 0.99)
        #expect(!huge.isComplete(balance: almost))
    }

    @Test func failedDurableTransferLeavesLedgerUnchanged() throws {
        let (store, card) = fixture()
        let daily = try #require(store.cards.first(where: { $0.isSpendable }))
        let goal = SavingsGoal(cardID: card.id, name: "Trip", target: Money(minorUnits: 5000, currencyCode: "GBP"))
        var snapshot = store.snapshot
        snapshot.savingsGoals = [goal]
        let failing = MoneyStore(snapshot: snapshot, writer: SnapshotWriter(save: { _ in throw CocoaError(.fileWriteNoPermission) }, remove: {}))
        let amount = Money(minorUnits: 1000, currencyCode: "GBP")
        for _ in 0..<2 {
            #expect(!failing.moveGoalMoney(goalID: goal.id, otherCardID: daily.id, amount: amount, withdrawing: false))
            #expect(failing.goalMoveProblem == .disk)
            #expect(failing.payments == snapshot.payments)
            #expect(failing.balance(of: card).minorUnits == 2500)
        }
    }

    @Test func unavailablePlanFXDoesNotMoveMoney() throws {
        let (store, card) = fixture()
        var snapshot = store.snapshot
        snapshot.plan.limit = Money(minorUnits: 10000, currencyCode: "EUR")
        let goal = SavingsGoal(cardID: card.id, name: "Trip", target: Money(minorUnits: 5000, currencyCode: "GBP"))
        snapshot.savingsGoals = [goal]
        let foreign = MoneyStore(snapshot: snapshot)
        foreign.rates = nil
        let daily = try #require(foreign.cards.first(where: { $0.isSpendable }))
        #expect(!foreign.moveGoalMoney(goalID: goal.id, otherCardID: daily.id, amount: Money(minorUnits: 1000, currencyCode: "GBP"), withdrawing: false))
        #expect(foreign.goalMoveProblem == .needsRate)
        #expect(foreign.payments.isEmpty)
    }
}

extension SavingsGoalTests {
    @Test func cancelledGoalTransferDoesNotWriteOrDuplicate() async throws {
        let (store, card) = fixture()
        let daily = try #require(store.cards.first(where: { $0.isSpendable }))
        let goal = SavingsGoal(cardID: card.id, name: "Trip", target: Money(minorUnits: 5000, currencyCode: "GBP"))
        #expect(store.saveGoal(goal))
        let before = store.snapshot
        let amount = Money(minorUnits: 1000, currencyCode: "GBP")
        let task = Task { @MainActor in
            store.moveGoalMoney(goalID: goal.id, otherCardID: daily.id, amount: amount, withdrawing: false)
        }
        task.cancel()
        let accepted = await task.value
        #expect(!accepted)
        #expect(store.payments == before.payments)
        #expect(store.plan == before.plan)
        #expect(store.moveGoalMoney(goalID: goal.id, otherCardID: daily.id, amount: amount, withdrawing: false))
        #expect(store.payments.count == before.payments.count + 1)
    }

    @Test func undoAndRestoreDeletedGoalMove() throws {
        let (store, card) = fixture()
        let daily = try #require(store.cards.first(where: { $0.isSpendable }))
        let goal = SavingsGoal(cardID: card.id, name: "Trip", target: Money(minorUnits: 5000, currencyCode: "GBP"))
        #expect(store.saveGoal(goal))
        let amount = Money(minorUnits: 1000, currencyCode: "GBP")
        #expect(store.moveGoalMoney(goalID: goal.id, otherCardID: daily.id, amount: amount, withdrawing: false))
        let payment = try #require(store.payments.last)
        store.delete(payment)
        #expect(store.balance(of: card).minorUnits == 2500)
        store.undoLastChange()
        #expect(store.payments == [payment])
        #expect(store.balance(of: card).minorUnits == 3500)
        #expect(store.balance(of: daily).minorUnits == 9000)
        store.delete(payment)
        #expect(store.payments.isEmpty)
        #expect(store.balance(of: card).minorUnits == 2500)
    }

    @Test func legacyPlanRetainsManualLimitAfterGoalMove() throws {
        let (store, card) = fixture()
        var snapshot = store.snapshot
        snapshot.plan.cycleOpeningCash = nil
        snapshot.plan.limit = Money(minorUnits: 10000, currencyCode: "GBP")
        snapshot.plan.setAside = 10000
        let legacy = MoneyStore(snapshot: snapshot)
        let daily = try #require(legacy.cards.first(where: { $0.isSpendable }))
        let goal = SavingsGoal(cardID: card.id, name: "Trip", target: Money(minorUnits: 5000, currencyCode: "GBP"))
        #expect(legacy.saveGoal(goal))
        #expect(legacy.moveGoalMoney(goalID: goal.id, otherCardID: daily.id, amount: Money(minorUnits: 1000, currencyCode: "GBP"), withdrawing: false))
        #expect(legacy.plan.cycleOpeningCash == nil)
        #expect(legacy.plan.limit == snapshot.plan.limit)
        #expect((legacy.plan.setAside ?? 0) <= legacy.maxSetAside)
        #expect(legacy.balance(of: card).minorUnits == 3500)
    }

    @Test func accumulatedMovementOverflowIsRejectedEvenWithOpeningOffset() throws {
        let (store, _) = fixture()
        var snapshot = store.snapshot
        let source = Card(name: "Daily", currencyCode: "GBP", tint: .ink, openingBalance: 10000)
        let target = Card(name: "Savings", currencyCode: "GBP", tint: .violet, openingBalance: -10000, isSpendable: false)
        snapshot.cards = [source, target]
        snapshot.payments = [Payment(kind: .moneyIn, amount: Money(minorUnits: Int.max - 1, currencyCode: "GBP"), category: .other, cardID: target.id, note: "Existing", date: .now)]
        let goal = SavingsGoal(cardID: target.id, name: "Large", target: Money(minorUnits: Int.max, currencyCode: "GBP"))
        snapshot.savingsGoals = [goal]
        let value = MoneyStore(snapshot: snapshot)
        let before = value.payments
        #expect(!value.moveGoalMoney(goalID: goal.id, otherCardID: source.id, amount: Money(minorUnits: 2, currencyCode: "GBP"), withdrawing: false))
        #expect(value.payments == before)
    }
}
