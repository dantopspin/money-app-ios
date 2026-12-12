import Foundation
import Testing
@testable import MoneyApp

/// Defects found while verifying the release audit.
@MainActor
@Suite("Release audit: defects found while verifying")
struct AuditRegressionTests {
    private static let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        return calendar
    }()

    private let now = Date(timeIntervalSince1970: 1_736_942_400) // 2025-01-15 12:00 UTC

    private func usd(_ units: Int) -> Money { Money(minorUnits: units, currencyCode: "USD") }

    private func ledger() -> MoneySnapshot {
        let start = Self.calendar.startOfDay(for: now)
        let plan = SpendingPlan(limit: usd(100_000), start: start,
                                end: Self.calendar.date(byAdding: .day, value: 15, to: start)!,
                                cycleOpeningCash: 100_000)
        return MoneySnapshot(cards: [Card(name: "Main", currencyCode: "USD", tint: .violet, openingBalance: 100_000)],
                             payments: [], bills: [], plan: plan, checkItems: [])
    }

    @Test("A ledger with a one-sided move from an older version can be backed up and restored")
    func legacyMoveBackup() throws {
        var snapshot = ledger()
        let legacy = Payment(payload: .legacyOneSidedTransfer, amount: usd(2_000), category: .other, cardID: snapshot.cards[0].id, date: now)
        snapshot.payments = [legacy]
        let preview = try LocalBackupService.inspect(LocalBackupService.createArchive(from: snapshot))
        #expect(preview.snapshot.payments == [legacy])
        let target = MoneyStore(snapshot: ledger(), now: now, calendar: Self.calendar)
        try target.restoreFromBackup(preview, attachmentFolder: FileManager.default.temporaryDirectory.appending(path: "audit-\(UUID().uuidString)"))
        #expect(target.balance(of: target.cards[0]) == usd(98_000))

        // Money credited to no card is still damage, not history.
        var broken = legacy
        broken.destinationAmount = usd(2_000)
        snapshot.payments = [broken]
        #expect(throws: LocalBackupError.invalidSnapshot) { _ = try LocalBackupService.createArchive(from: snapshot) }
    }

    @Test("At midnight a payment dated for the new day reaches balances, flows and categories")
    func midnightRefreshesCachedTotals() throws {
        let store = MoneyStore(snapshot: ledger(), now: now, calendar: Self.calendar)
        let card = store.cards[0]
        let tomorrow = try #require(Self.calendar.date(byAdding: .day, value: 1, to: now))
        #expect(store.save(Payment(amount: usd(3_000), category: .groceries, cardID: card.id, date: tomorrow)))
        #expect(store.balance(of: card) == usd(100_000))
        #expect(store.cardCycleFlows[card.id]?.expenses == 0)
        #expect(store.spent(on: .groceries) == 0)
        // Only the clock moves: no payment, card or plan changes to clear the caches.
        store.now = tomorrow
        #expect(store.balance(of: card) == usd(97_000))
        #expect(store.cardCycleFlows[card.id]?.expenses == 3_000)
        #expect(store.spent(on: .groceries) == 3_000)
    }

    @Test("Edit plan doesn't offer income that hasn't arrived")
    func planDraftIgnoresFutureIncome() throws {
        let store = MoneyStore(snapshot: ledger(), now: now, calendar: Self.calendar)
        let payday = store.plan.end
        let before = store.planDraftBasis(payday: payday, spendable: [:])
        let later = try #require(Self.calendar.date(byAdding: .day, value: 5, to: now))
        #expect(store.save(Payment(kind: .moneyIn, amount: usd(40_000), category: .income, cardID: store.cards[0].id, date: later)))
        let after = store.planDraftBasis(payday: payday, spendable: [:])
        #expect(after.previewCycleLimit == before.previewCycleLimit)
        #expect(after.reserveCap == before.reserveCap)
        // The sheet's limit and the one saving enforces must agree.
        #expect(store.commitPlanDraftDetailed(payday: payday, rhythm: .monthly, spendable: [:], setAside: after.reserveCap) == .saved)
    }

    @Test("Statements with both a signed amount and an in/out pair still import")
    func amountAlongsidePair() throws {
        // Monzo's column layout.
        let monzo = """
        Transaction ID,Date,Time,Type,Name,Emoji,Category,Amount,Currency,Local amount,Local currency,Notes and #tags,Address,Receipt,Description,Category split,Money Out,Money In
        tx_1,01/12/2026,09:00:00,Card payment,Cafe,,Eating out,-4.50,GBP,-4.50,GBP,,,,CAFE,,-4.50,
        tx_2,02/12/2026,09:00:00,Faster payment,Work,,Income,100.00,GBP,100.00,GBP,,,,WORK,,,100.00
        """
        let result = try CSVImporter.parse(monzo, fractionDigits: 2)
        #expect(result.skippedLines == 0)
        #expect(result.rows.map(\.minorUnits) == [450, 10_000])
        #expect(result.rows.map(\.isMoneyIn) == [false, true])
    }

    @Test("A currency sign in the amount heading doesn't stop an import", arguments: ["Amount ($)", "Amount(USD)", "Amount USD", "Сумма (₸)"])
    func amountHeadings(heading: String) throws {
        let rows = try CSVImporter.parse("Date,\(heading),Description\n2026-12-01,-15.00,Coffee", fractionDigits: 2).rows
        #expect(rows.map(\.minorUnits) == [1_500])
    }
}
