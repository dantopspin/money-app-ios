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
        let other = Card(name: "Other", currencyCode: "USD", tint: .mint, openingBalance: 0)
        snapshot.cards.append(other)
        broken = legacy
        broken.destinationCardID = other.id
        broken.destinationAmount = usd(0)
        snapshot.payments = [broken]
        #expect(throws: LocalBackupError.invalidSnapshot) { _ = try LocalBackupService.createArchive(from: snapshot) }
        // A card with no amount recorded is incomplete, but must not stop the backup.
        broken.destinationAmount = nil
        snapshot.payments = [broken]
        let incomplete = try LocalBackupService.inspect(LocalBackupService.createArchive(from: snapshot))
        #expect(incomplete.snapshot.payments == [broken])
    }

    @Test("Onboarding history preserves the entered balance and skips duplicates")
    func onboardingImport() {
        let store = MoneyStore(snapshot: ledger(), now: now, calendar: Self.calendar)
        let id = store.cards[0].id
        let rows = [
            ImportedRow(date: now, minorUnits: 250, isMoneyIn: false, note: "Lunch", category: .other),
            ImportedRow(date: now, minorUnits: 100, isMoneyIn: true, note: "Refund", category: .income),
            ImportedRow(date: now.addingTimeInterval(86400), minorUnits: 500, isMoneyIn: false, note: "Tomorrow", category: .other)
        ]
        #expect(store.importPayments(rows, into: id, preserveBalance: true) == 3)
        #expect(store.cards[0].openingBalance == 100_150)
        #expect(store.balance(of: store.cards[0]) == usd(100_000))
        #expect(store.importPayments(rows, into: id, preserveBalance: true) == 0)
        #expect(store.balance(of: store.cards[0]) == usd(100_000))
    }

    @Test("Failed onboarding import restores the original opening balance and payments")
    func failedHistoryImport() {
        let snapshot = ledger()
        let writer = SnapshotWriter(save: { _ in throw CocoaError(.fileWriteNoPermission) }, remove: {})
        let store = MoneyStore(snapshot: snapshot, now: now, calendar: Self.calendar, writer: writer)
        let row = ImportedRow(date: now, minorUnits: 250, isMoneyIn: false, note: "Lunch", category: .other)
        #expect(store.importPayments([row], into: snapshot.cards[0].id, preserveBalance: true) == 0)
        #expect(store.cards[0].openingBalance == snapshot.cards[0].openingBalance)
        #expect(store.payments == snapshot.payments)
        #expect(store.plan == snapshot.plan)
    }

    @Test("Russian suggestions respect local banks without assuming a US bank")
    func bankLanguage() {
        let locale = Locale(identifier: "ru_US")
        #expect(!BankSuggestion.suggestions(for: "US", locale: locale).contains { $0.name == "Chase" })
        #expect(BankSuggestion.suggestions(for: "KZ", locale: locale).first?.name == "Kaspi Gold")
        #expect(BankSuggestion.suggestions(for: "RU", locale: locale).first?.name == "Сбер")
    }

    @Test("A stale balance check cannot offset an intervening payment")
    func staleBalance() {
        let store = MoneyStore(snapshot: ledger(), now: now, calendar: Self.calendar)
        let id = store.cards[0].id
        let row = ImportedRow(date: now, minorUnits: 250, isMoneyIn: false, note: "Lunch", category: .other)
        #expect(store.importPayments([row], into: id, preserveBalance: false) == 1)
        #expect(!store.reconcileAccount(cardID: id, actualBalance: usd(100_000), expectedRecorded: usd(100_000)))
        #expect(store.balance(of: store.cards[0]) == usd(99_750))
        #expect(store.cards[0].balanceAdjustments?.isEmpty != false)
        #expect(store.reconcileAccount(cardID: id, actualBalance: usd(-50), expectedRecorded: usd(99_750)))
        #expect(store.reconcileAccount(cardID: id, actualBalance: usd(-50), expectedRecorded: usd(-50)))
        #expect(store.cards[0].balanceAdjustments?.count == 1)
        #expect(store.balance(of: store.cards[0]) == usd(-50))
        #expect(store.payments.count == 1)
    }

    @Test("Balance reminders require recent activity and respect checks and corrections")
    func checkCadence() {
        var snapshot = ledger()
        let id = snapshot.cards[0].id
        for _ in 0..<5 {
            snapshot.payments.append(Payment(amount: usd(100), category: .other, cardID: id, date: now))
        }
        let store = MoneyStore(snapshot: snapshot, now: now, calendar: Self.calendar)
        #expect(store.balanceCheckCandidate(after: nil)?.id == id)
        #expect(store.balanceCheckCandidate(after: now) == nil)
        #expect(store.balanceCheckCandidate(after: Self.calendar.date(byAdding: .day, value: -7, to: now))?.id == id)
        #expect(store.reconcileAccount(cardID: id, actualBalance: usd(99_400)))
        #expect(store.balanceCheckCandidate(after: nil) == nil)
        snapshot.payments.removeLast()
        let quiet = MoneyStore(snapshot: snapshot, now: now, calendar: Self.calendar)
        #expect(quiet.balanceCheckCandidate(after: nil) == nil)
    }

    @Test("Only unlinked empty accounts can switch currencies")
    func fundedCurrency() {
        let store = MoneyStore(snapshot: ledger(), now: now, calendar: Self.calendar)
        var card = store.cards[0]
        card.currencyCode = "JPY"
        #expect(!store.upsertCard(card))
        #expect(store.cards[0].currencyCode == "USD")
        let empty = Card(name: "Empty", currencyCode: "USD", tint: .mint, openingBalance: 0)
        #expect(store.upsertCard(empty))
        #expect(store.canChangeCurrency(of: empty))
        let income = RecurringIncome(name: "Pay", amount: usd(200), cardID: empty.id, nextExpectedDate: now)
        #expect(store.saveRecurringIncome(income))
        #expect(!store.canChangeCurrency(of: empty))
    }

    @Test("An old editor cannot rewind a received salary after leap February")
    func recurringEdit() throws {
        let cal = Self.calendar
        let jan = try #require(cal.date(from: DateComponents(year: 2024, month: 1, day: 31)))
        let store = MoneyStore(snapshot: ledger(), now: now, calendar: cal)
        let item = RecurringIncome(name: "Pay", amount: usd(200), cardID: store.cards[0].id, nextExpectedDate: jan)
        #expect(store.saveRecurringIncome(item))
        #expect(store.confirmRecurringIncome(id: item.id, expectedDate: jan))
        #expect(!store.saveRecurringIncome(item))
        let feb = try #require(store.activeRecurringIncomes.first?.nextExpectedDate)
        #expect(cal.component(.day, from: feb) == 29)
        #expect(store.confirmRecurringIncome(id: item.id, expectedDate: feb))
        let march = try #require(store.activeRecurringIncomes.first?.nextExpectedDate)
        #expect(cal.component(.day, from: march) == 31)
        #expect(store.payments.count == 2)
    }

    @Test("Overlapping statements retain repeat purchases and partial refunds once")
    func overlappingStatements() {
        let store = MoneyStore(snapshot: ledger(), now: now, calendar: Self.calendar)
        let id = store.cards[0].id
        let coffee = ImportedRow(date: now, minorUnits: 500, isMoneyIn: false, note: "Coffee", category: .other)
        let copy = ImportedRow(date: now, minorUnits: 500, isMoneyIn: false, note: " COFFEE ", category: .other)
        let refund = ImportedRow(date: now, minorUnits: 100, isMoneyIn: true, note: "Coffee", category: .refund)
        #expect(store.importPayments([coffee], into: id) == 1)
        #expect(store.importPayments([copy, coffee, refund], into: id) == 2)
        #expect(store.importPayments([copy, coffee, refund], into: id) == 0)
        #expect(store.balance(of: store.cards[0]) == usd(99_100))
        #expect(store.payments.filter { $0.category == .refund }.count == 1)
    }

    @Test("Rejected card updates restore the ledger and plan")
    func failedCardUpdate() {
        let snapshot = ledger()
        let writer = SnapshotWriter(save: { _ in throw CocoaError(.fileWriteNoPermission) }, remove: {})
        let store = MoneyStore(snapshot: snapshot, now: now, calendar: Self.calendar, writer: writer)
        var card = store.cards[0]
        card.isSpendable = false
        let originalPlan = store.plan
        #expect(!store.upsertCard(card))
        #expect(store.cards == snapshot.cards)
        #expect(store.plan == originalPlan)
    }

    @Test("Privacy clears remembered balances in every currency without changing other settings")
    func clearAmounts() throws {
        let suite = UUID().uuidString
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        defaults.set(100, forKey: "today.lastSeenAmount.USD")
        defaults.set(-20, forKey: "today.lastSeenAmount.KZT")
        defaults.set(true, forKey: "today.maskBalances")
        MoneyStore.clearRememberedAmounts(in: defaults)
        #expect(defaults.object(forKey: "today.lastSeenAmount.USD") == nil)
        #expect(defaults.object(forKey: "today.lastSeenAmount.KZT") == nil)
        #expect(defaults.bool(forKey: "today.maskBalances"))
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

    /// Keys a ledger of each age didn't have yet.
    private static let laterKeys: [Int: [String]] = [
        0: ["version", "widgetLedgerID", "customCategories", "favoritePayments", "recurringIncomes", "merchantRules",
            "tripBudgets", "debts", "things", "archivedCycles", "unseenCycleSummary", "defaultCardID", "savingsGoals", "checkItems"],
        7: ["widgetLedgerID", "favoritePayments", "recurringIncomes", "merchantRules", "tripBudgets"],
        14: ["widgetLedgerID"],
    ]

    @Test("A ledger from an older version opens, saves and reopens with the same money", arguments: [0, 7, 14])
    func migration(version: Int) throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "audit-\(UUID().uuidString)", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        var old = ledger()
        old.payments = [
            Payment(amount: usd(1_250), category: .groceries, cardID: old.cards[0].id, note: "Shop", date: now),
            Payment(kind: .moneyIn, amount: usd(5_000), category: .income, cardID: old.cards[0].id, note: "Refund", date: now),
        ]
        var json = try #require(try JSONSerialization.jsonObject(with: JSONEncoder().encode(old)) as? [String: Any])
        json["version"] = version
        for key in try #require(Self.laterKeys[version]) { json[key] = nil }
        try JSONSerialization.data(withJSONObject: json).write(to: folder.appending(path: "money.json"))

        for launch in 1...2 {
            guard case .loaded(let saved) = MoneySnapshot.load(from: folder) else {
                Issue.record("Launch \(launch) didn't load a version \(version) ledger")
                return
            }
            let store = MoneyStore(snapshot: saved, now: now, calendar: Self.calendar,
                                   writer: SnapshotWriter(save: { try $0.save(in: folder) }, remove: {}))
            #expect(store.payments == old.payments)
            #expect(store.balance(of: store.cards[0]) == usd(103_750))
            #expect(store.plan.limit == (launch == 1 ? usd(100_000) : usd(105_000)))
            try store.commitDurably()
            #expect(store.plan.limit == usd(105_000))
        }
        guard case .loaded(let final) = MoneySnapshot.load(from: folder) else { return }
        #expect(final.version == MoneySnapshot.currentVersion)
    }
}
