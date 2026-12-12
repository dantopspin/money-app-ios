import Foundation
import Testing
@testable import MoneyApp

/// One independent check per finding of the release audit, written against behaviour
/// rather than the implementation, so the same file also compiles and runs against
/// builds from before the fixes.
@MainActor
@Suite("Release audit: the 19 findings", .serialized)
struct AuditVerificationTests {
    private struct DiskFull: Error {}

    private final class Disk: @unchecked Sendable {
        var isFull = false
        var last: MoneySnapshot?
        var writer: SnapshotWriter {
            SnapshotWriter(save: { [self] in
                if isFull { throw DiskFull() }
                last = $0
            }, remove: {})
        }
    }

    private static let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        return calendar
    }()

    private let now = Date(timeIntervalSince1970: 1_736_942_400) // 2025-01-15 12:00 UTC

    private func day(_ offset: Int) -> Date {
        Self.calendar.date(byAdding: .day, value: offset, to: now)!
    }

    private func usd(_ units: Int) -> Money { Money(minorUnits: units, currencyCode: "USD") }

    private func ledger(cards extra: [Card] = []) -> MoneySnapshot {
        let start = Self.calendar.startOfDay(for: now)
        let plan = SpendingPlan(limit: usd(100_000), start: start,
                                end: Self.calendar.date(byAdding: .day, value: 15, to: start)!,
                                cycleOpeningCash: 100_000)
        let card = Card(name: "Main", currencyCode: "USD", tint: .violet, openingBalance: 100_000)
        return MoneySnapshot(cards: [card] + extra, payments: [], bills: [], plan: plan, checkItems: [])
    }

    private func store(_ snapshot: MoneySnapshot? = nil, now date: Date? = nil, disk: Disk? = nil) -> MoneyStore {
        MoneyStore(snapshot: snapshot ?? ledger(), now: date ?? now, calendar: Self.calendar, writer: disk?.writer)
    }

    private func temporaryFolder() throws -> URL {
        let url = FileManager.default.temporaryDirectory.appending(path: "audit-\(UUID().uuidString)", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    @Test("1. Income dated later this cycle doesn't raise today's number")
    func futureIncome() {
        let store = store()
        let before = store.allowance.dailyAmount
        #expect(store.save(Payment(kind: .moneyIn, amount: usd(50_000), category: .income, cardID: store.cards[0].id, date: day(4))))
        #expect(store.plan.limit == usd(100_000))
        #expect(store.allowance.dailyAmount == before)
    }

    @Test("2. A salary due on the 31st doesn't drift to the 28th", arguments: [Bill.Repeat.monthly, .everyThreeMonths])
    func recurringIncomeDrift(repeats: Bill.Repeat) throws {
        let first = try #require(Self.calendar.date(from: DateComponents(year: 2024, month: repeats == .monthly ? 1 : 8, day: 31, hour: 9)))
        var snapshot = ledger()
        let income = RecurringIncome(name: "Salary", amount: usd(1_000), cardID: snapshot.cards[0].id, repeats: repeats, nextExpectedDate: first)
        snapshot.recurringIncomes = [income]
        var days: [Int] = []
        for _ in 0..<4 {
            let due = snapshot.recurringIncomes[0].nextExpectedDate
            let store = MoneyStore(snapshot: snapshot, now: due, calendar: Self.calendar)
            #expect(store.confirmRecurringIncome(id: income.id, expectedDate: due))
            // Through JSON each time, as a relaunch would.
            snapshot = try JSONDecoder().decode(MoneySnapshot.self, from: JSONEncoder().encode(store.snapshot))
            days.append(Self.calendar.component(.day, from: snapshot.recurringIncomes[0].nextExpectedDate))
        }
        // Monthly: Feb (leap) 29, Mar 31, Apr 30, May 31. Quarterly: Nov 30, Feb 28, May 31, Aug 31.
        #expect(days == (repeats == .monthly ? [29, 31, 30, 31] : [30, 28, 31, 31]))
    }

    @Test("3. Undoing a delete brings the receipt back with the payment")
    func receiptSurvivesUndo() async throws {
        let disk = Disk()
        let store = store(disk: disk)
        let name = "\(UUID().uuidString).jpg"
        try AttachmentStore.saveRawSyncedData(Data([1, 2, 3]), filename: name)
        defer { AttachmentStore.delete(filename: name) }
        var payment = Payment(amount: usd(500), category: .groceries, cardID: store.cards[0].id, date: now)
        payment.attachmentFilename = name
        #expect(store.save(payment))
        store.delete(payment)
        store.undoLastChange()
        try await Task.sleep(for: .milliseconds(300))
        #expect(store.payments.map(\.attachmentFilename) == [name])
        #expect(AttachmentStore.loadData(filename: name) == Data([1, 2, 3]))
    }

    @Test("4. Correcting a card's currency keeps its opening amount")
    func openingBalance() {
        let card = Card(name: "Cash", currencyCode: "GBP", tint: .violet, openingBalance: 12_300)
        for (code, expected) in [("JPY", 123), ("KWD", 123_000), ("EUR", 12_300)] {
            let editor = CardEditorModel(card: card, defaultCurrency: "GBP")
            editor.currencyCode = code
            #expect(editor.makeCard(existing: card).openingBalance == expected, "\(code)")
        }
    }

    @Test("5. A capture that fails to save takes back only its own change")
    func failedCaptureKeepsConcurrentEdit() async {
        let disk = Disk()
        let store = store(disk: disk)
        let keep = Payment(amount: usd(700), category: .other, cardID: store.cards[0].id, note: "Keep me", date: now)
        disk.isFull = true
        let capture = Task { @MainActor in
            try await CatchBankAlertIntent.execute(message: "Card ending 1234: USD 12.50 spent at Cafe", store: store,
                                                   hasFinishedOnboarding: true, isPro: { true })
        }
        let edit = Task { @MainActor in
            await Task.yield()
            store.payments.append(keep)
        }
        await edit.value
        let result = await capture.result
        guard case .failure = result else {
            Issue.record("The capture reported success on a full disk")
            return
        }
        #expect(store.payments.map(\.note) == ["Keep me"])
        #expect(store.checkItems.isEmpty)
    }

    @Test("6, 18. Nothing over the restore limit is exported or read into memory")
    func archiveLimits() throws {
        let folder = try temporaryFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let huge = folder.appending(path: "huge.json")
        try Data().write(to: huge)
        let handle = try FileHandle(forWritingTo: huge)
        try handle.truncate(atOffset: UInt64(LocalBackupArchive.maxArchiveBytes) * 8)
        try handle.close()
        #expect(throws: LocalBackupError.fileTooLarge) { _ = try LocalBackupService.readArchive(at: huge) }

        // 40 receipts at the 2 MB cap are 80 MB raw, but 107 MB once encoded.
        var snapshot = ledger()
        for index in 0..<40 {
            let name = "\(index).jpg"
            try Data(count: AttachmentStore.maxStoredBytes).write(to: folder.appending(path: name))
            var payment = Payment(amount: usd(100), category: .other, cardID: snapshot.cards[0].id, date: now)
            payment.attachmentFilename = name
            snapshot.payments.append(payment)
        }
        #expect(throws: LocalBackupError.fileTooLarge) {
            _ = try LocalBackupService.createArchive(from: snapshot, attachmentFolder: folder)
        }
    }

    @Test("7. A backup missing a receipt isn't reported as complete")
    func missingReceipt() throws {
        let folder = try temporaryFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        var snapshot = ledger()
        var payment = Payment(amount: usd(100), category: .other, cardID: snapshot.cards[0].id, date: now)
        payment.attachmentFilename = "gone.jpg"
        snapshot.payments = [payment]
        #expect(throws: LocalBackupError.invalidAttachment("gone.jpg")) {
            _ = try LocalBackupService.createArchive(from: snapshot, attachmentFolder: folder)
        }
    }

    @Test("8. An interrupted erase never comes back as a first run with sample data")
    func interruptedErase() throws {
        let folder = try temporaryFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        try ledger().save(in: folder)
        try Data().write(to: folder.appending(path: MoneySnapshot.erasingName))
        // `.empty` is what makes `launch` fill in the sample month.
        for _ in 0..<2 {
            if case .empty = MoneySnapshot.load(from: folder) { Issue.record("Treated as a first run") }
        }
        #expect(!FileManager.default.fileExists(atPath: folder.appending(path: "money.json").path()))
        // A new ledger ends the erased state.
        try ledger().save(in: folder)
        guard case .loaded = MoneySnapshot.load(from: folder) else {
            Issue.record("The ledger saved after an erase didn't load")
            return
        }
    }

    @Test("9. An erase that stops half way never leaves a ledger without its receipts")
    func partialErase() throws {
        let folder = try temporaryFolder()
        let locked = folder.appending(path: "money-damaged-1.json", directoryHint: .isDirectory)
        defer {
            try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: locked.path(percentEncoded: false))
            try? FileManager.default.removeItem(at: folder)
        }
        try ledger().save(in: folder)
        let receipts = folder.appending(path: "Attachments", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: receipts, withIntermediateDirectories: true)
        try Data([1]).write(to: receipts.appending(path: "a.jpg"))
        try FileManager.default.createDirectory(at: locked, withIntermediateDirectories: true)
        try Data([1]).write(to: locked.appending(path: "inside"))
        try FileManager.default.setAttributes([.posixPermissions: 0o555], ofItemAtPath: locked.path(percentEncoded: false))

        #expect(throws: (any Error).self) { try MoneySnapshot.deleteSaved(in: folder) }
        if case .loaded = MoneySnapshot.load(from: folder) {
            #expect(FileManager.default.fileExists(atPath: receipts.appending(path: "a.jpg").path()), "The ledger loads, but its receipts are gone")
        }
    }

    @Test("10. Restoring an old backup opens the current cycle")
    func restoreRollsCycle() throws {
        let folder = try temporaryFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let preview = try LocalBackupService.inspect(LocalBackupService.createArchive(from: ledger(), attachmentFolder: folder))
        let target = store(now: day(70))
        try target.restoreFromBackup(preview, attachmentFolder: folder)
        #expect(target.plan.contains(target.now))
        #expect(!target.archivedCycles.isEmpty)
    }

    @Test("11. A widget tap queued before a restore isn't logged to the restored ledger")
    func staleWidgetTap() throws {
        let folder = try temporaryFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        var snapshot = ledger()
        let preset = FavoritePayment(note: "Coffee", amount: usd(450), category: .eatingOut)
        snapshot.favoritePayments = [preset]
        let preview = try LocalBackupService.inspect(LocalBackupService.createArchive(from: snapshot, attachmentFolder: folder))
        let target = store(snapshot)
        let queue = folder.appending(path: "queue", directoryHint: .isDirectory)
        func tap() -> PendingWidgetQuickAdd {
            PendingWidgetQuickAdd(id: UUID(), presetID: preset.id, title: "Coffee", amountMinorUnits: 450,
                                  currencyCode: "USD", categoryRaw: preset.category.rawValue, requestedAt: now)
        }
        // A tap on an unreplaced ledger still counts, including one queued by the previous version.
        #expect(PendingWidgetQuickAdd.enqueue(tap(), in: queue))
        #expect(target.drainPendingWidgetQuickAdds(in: queue, isBiometricLocked: false) == 1)
        #expect(PendingWidgetQuickAdd.enqueue(tap(), in: queue))
        try target.restoreFromBackup(preview, attachmentFolder: folder.appending(path: "receipts"))
        #expect(target.drainPendingWidgetQuickAdds(in: queue, isBiometricLocked: false) == 0)
        #expect(target.payments.isEmpty)
    }

    @Test("12. Reconciling an account ignores payments that haven't happened")
    func reconcileIgnoresFuture() {
        let store = store()
        let card = store.cards[0]
        #expect(store.save(Payment(amount: usd(30_000), category: .other, cardID: card.id, date: day(3))))
        #expect(store.balance(of: card) == usd(100_000))
        #expect(store.setBankBalance(cardID: card.id, balance: usd(100_000)))
        #expect((store.cards[0].balanceAdjustments ?? []).isEmpty)
    }

    @Test("13. A replaced receipt is deleted only once the new one is saved")
    func receiptReplacement() async throws {
        let disk = Disk()
        let store = store(disk: disk)
        let old = "\(UUID().uuidString).jpg", new = "\(UUID().uuidString).jpg"
        for name in [old, new] { try AttachmentStore.saveRawSyncedData(Data(name.utf8), filename: name) }
        defer { for name in [old, new] { AttachmentStore.delete(filename: name) } }
        var payment = Payment(amount: usd(500), category: .groceries, cardID: store.cards[0].id, date: now)
        payment.attachmentFilename = old
        #expect(store.save(payment))
        store.save()
        disk.isFull = true
        payment.attachmentFilename = new
        store.save(payment)
        try await Task.sleep(for: .milliseconds(300))
        #expect(disk.last?.payments.first?.attachmentFilename == old)
        #expect(AttachmentStore.loadData(filename: old) != nil, "The saved ledger points at a deleted receipt")
    }

    @Test("14. An account number is never read as an amount")
    func csvColumns() throws {
        for header in ["Credit Card", "Credit Card Number", "Debit Card"] {
            let rows = try CSVImporter.parse("Date,Amount,\(header),Description\n2026-12-01,-15.00,1234,Coffee", fractionDigits: 2).rows
            #expect(rows.map(\.minorUnits) == [1_500], "\(header)")
            #expect(rows.allSatisfy { !$0.isMoneyIn }, "\(header)")
        }
    }

    @Test("15. The same amount at the same shop on two cards is two payments")
    func alertsOnTwoCards() {
        var one = Card(name: "One", currencyCode: "USD", tint: .ink, openingBalance: 0)
        one.lastFour = "1111"
        var two = Card(name: "Two", currencyCode: "USD", tint: .ink, openingBalance: 0)
        two.lastFour = "2222"
        let store = store(ledger(cards: [one, two]))
        for last in ["1111", "2222", "1111"] {
            #expect(store.catchPayment(amount: usd(900), merchant: "Shop", source: .bankAlert, cardLastFour: last))
        }
        #expect(store.checkItems.map(\.suggestedCardID) == [one.id, two.id])
    }

    @Test("16. Switching to a card in another currency keeps the fraction")
    func currencySwitchFraction() {
        let model = AddPaymentModel(editing: nil, currencyCode: "GBP")
        model.input = AmountInput(money: Money(minorUnits: 1_275, currencyCode: "GBP"))
        model.matchCurrency("KWD")
        #expect(model.input.minorUnits == 12_750)
        model.matchCurrency("GBP")
        #expect(model.input.minorUnits == 1_275)
    }

    @Test("17. Rates already on the phone settle payments that were waiting for them")
    func pendingConversion() async {
        let euro = Card(name: "Euro", currencyCode: "EUR", tint: .ink, openingBalance: 0)
        let store = store(ledger(cards: [euro]))
        store.rates = nil
        #expect(store.save(Payment(amount: Money(minorUnits: 1_000, currencyCode: "EUR"), category: .other, cardID: euro.id, date: now)))
        #expect(store.pendingConversionCount == 1)
        store.rates = RateTable(base: "USD", rates: ["EUR": 2], updatedAt: now)
        _ = await store.refreshRates(fetch: { throw URLError(.notConnectedToInternet) })
        #expect(store.pendingConversionCount == 0)
        #expect(store.payments[0].planAmount == usd(500))
    }

    @Test("19. Trips forget a deleted payment and remember an undone one")
    func tripMembership() {
        let store = store()
        let payment = Payment(amount: usd(800), category: .other, cardID: store.cards[0].id, date: now)
        #expect(store.save(payment))
        #expect(store.saveTripBudget(TripBudget(name: "Trip", limit: nil, paymentIDs: [payment.id])))
        store.delete(payment)
        #expect(store.tripBudgets[0].paymentIDs.isEmpty)
        store.undoLastChange()
        #expect(store.tripBudgets[0].paymentIDs == [payment.id])
    }

    @Test("A Windows-1251 statement reads the same as a UTF-8 one")
    func windows1251() throws {
        let text = "Дата;Сумма;Описание\n01.12.2026;-1 234,56;Кофе и чай\n02.12.2026;500,00;Зарплата"
        let data = try #require(text.data(using: .windowsCP1251))
        #expect(String(data: data, encoding: .utf8) == nil)
        let decoded = try #require(CSVImporter.decode(data))
        #expect(decoded == text)
        let rows = try CSVImporter.parse(decoded, fractionDigits: 2).rows
        #expect(rows.map(\.minorUnits) == [123_456, 50_000])
        #expect(rows.map(\.isMoneyIn) == [false, true])
        #expect(rows.map(\.note) == ["Кофе и чай", "Зарплата"])
    }
}
