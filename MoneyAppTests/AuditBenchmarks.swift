import Foundation
import Testing
@testable import MoneyApp

/// Timings at 10,000 payments, the most a long-running user is expected to reach.
/// Prints them so a change can be judged; the ceilings only catch something pathological.
@MainActor
@Suite("Release audit: 10,000 payments", .serialized)
struct AuditBenchmarks {
    private static let count = 10_000
    private let calendar = Calendar(identifier: .gregorian)
    private let now = Date(timeIntervalSince1970: 1_736_942_400)

    private func report(_ name: String, runs: Int = 5, ceiling: Duration = .seconds(5), setUp: () -> Void = {}, _ work: () throws -> Void) rethrows {
        var samples: [Duration] = []
        for _ in 0..<runs {
            setUp()
            samples.append(try ContinuousClock().measure(work))
        }
        samples.sort()
        let median = samples[runs / 2]
        let ms = Double(median.components.seconds) * 1_000 + Double(median.components.attoseconds) / 1e15
        print("AUDIT-BENCH \(name): \(String(format: "%.2f", ms)) ms")
        #expect(median < ceiling, "\(name)")
    }

    private func makeStore(writer: SnapshotWriter? = nil) -> MoneyStore {
        let cards = [
            Card(name: "Everyday", currencyCode: "USD", tint: .violet, openingBalance: 500_000_000),
            Card(name: "Savings", currencyCode: "USD", tint: .ink, openingBalance: 100_000, isSpendable: false),
            Card(name: "Euro", currencyCode: "EUR", tint: .ink, openingBalance: 0),
        ]
        let start = calendar.date(byAdding: .day, value: -20, to: calendar.startOfDay(for: now))!
        let end = calendar.date(byAdding: .day, value: 10, to: calendar.startOfDay(for: now))!
        let bills = (0..<400).map { index in
            Bill(name: "Bill \(index)", amount: Money(minorUnits: 100 + index, currencyCode: "USD"),
                 dueDate: calendar.date(byAdding: .day, value: index % 9, to: now)!, repeats: .yearly)
        }
        let payments = (0..<Self.count).map { index in
            Payment(amount: Money(minorUnits: 100 + index % 900, currencyCode: "USD"),
                    category: SpendCategory.spending[index % SpendCategory.spending.count],
                    cardID: cards[0].id, note: "Payment \(index % 40)",
                    date: calendar.date(byAdding: .hour, value: -(index / 2), to: now)!)
        }
        var snapshot = MoneySnapshot(
            cards: cards, payments: payments, bills: bills,
            plan: SpendingPlan(limit: Money(minorUnits: 500_000_000, currencyCode: "USD"), start: start, end: end, cycleOpeningCash: 500_000_000),
            checkItems: []
        )
        snapshot.tripBudgets = (0..<50).map { trip in
            TripBudget(name: "Trip \(trip)", limit: nil, paymentIDs: Set(payments[(trip * 200)..<(trip * 200 + 200)].map(\.id)))
        }
        snapshot.savingsGoals = [SavingsGoal(cardID: cards[1].id, name: "Goal", target: Money(minorUnits: 900_000, currencyCode: "USD"))]
        return MoneyStore(snapshot: snapshot, now: now, calendar: calendar, writer: writer)
    }

    @Test func derivedFigures() throws {
        let store = makeStore()
        report("trip summaries, 50 trips", setUp: { store.revision += 1 }) {
            for trip in store.tripBudgets { _ = store.tripSummary(trip) }
        }
        report("allowance, 400 bills", setUp: { store.revision += 1 }) { _ = store.allowance }
        report("balances") {
            store.payments[0].note += "."
            for card in store.cards { _ = store.balance(of: card) }
        }
        report("edit plan basis") {
            store.payments[0].note += "."
            _ = store.planDraftBasis(payday: store.plan.end, spendable: [:])
        }
    }

    /// Half the everyday payments settle a bill, so each needs its bill looked up.
    @Test func linkedBills() {
        let store = makeStore()
        for index in 0..<400 {
            store.bills[index].paidOn = now
            store.payments[index].date = now
            store.payments[index].billID = store.bills[index].id
        }
        for index in 400..<2_000 { store.payments[index].date = now; store.payments[index].billID = store.bills[index % 400].id }
        report("allowance, 2,000 payments linked to bills today", setUp: { store.revision += 1 }) { _ = store.allowance }
    }

    @Test func importForeignStatement() {
        let rows = (0..<Self.count).map { index in
            ImportedRow(date: calendar.date(byAdding: .hour, value: -(index + 30), to: now)!, minorUnits: 100 + index,
                        isMoneyIn: false, note: "Row \(index)", category: .other)
        }
        var store = makeStore()
        report("import 10,000 rows in another currency", runs: 3, ceiling: .seconds(20), setUp: {
            store = makeStore()
            store.payments = []
            store.rates = RateTable(base: "USD", rates: ["EUR": 2], updatedAt: now)
        }) {
            #expect(store.importPayments(rows, into: store.cards[2].id) == Self.count)
        }
    }

    @Test func savings() throws {
        let store = makeStore(writer: SnapshotWriter(save: { _ in }, remove: {}))
        let goal = try #require(store.savingsGoals.first)
        report("savings transfer") {
            #expect(store.moveGoalMoney(goalID: goal.id, otherCardID: store.cards[0].id, amount: Money(minorUnits: 100, currencyCode: "USD"), withdrawing: false))
        }
    }

    @Test func storage() throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "audit-bench-\(UUID().uuidString)", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let snapshot = makeStore().snapshot
        try report("save ledger") { try snapshot.save(in: folder) }
        report("load ledger") { _ = MoneySnapshot.load(from: folder) }
        try report("export backup") { _ = try LocalBackupService.createArchive(from: snapshot, attachmentFolder: folder) }
        let receipts = folder.appending(path: "receipts", directoryHint: .isDirectory)
        report("receipt cleanup, 1,000 files", runs: 3, setUp: {
            try? FileManager.default.createDirectory(at: receipts, withIntermediateDirectories: true)
            for index in 0..<1_000 { try? Data([1]).write(to: receipts.appending(path: "\(index).jpg")) }
        }) {
            AttachmentStore.pruneOrphans(keeping: Set((0..<500).map { "\($0).jpg" }), in: receipts)
        }
    }
}
