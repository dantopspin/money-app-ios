import Foundation
import Testing
@testable import MoneyApp

@MainActor
@Suite("Release Hardening & Second-Pass Audit Regression Tests")
struct ReleaseHardeningAuditTests {
    private func makeIsolatedDir(_ label: String) throws -> URL {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("koppi-hardening-\(label)-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    private final class ToggleWriter: @unchecked Sendable {
        struct DiskFull: Error {}
        var shouldFail = false
        var savedSnapshots: [MoneySnapshot] = []
        var writer: SnapshotWriter {
            SnapshotWriter(
                save: { [self] snapshot in
                    if shouldFail { throw DiskFull() }
                    savedSnapshots.append(snapshot)
                },
                remove: {}
            )
        }
    }

    private func makeStore(
        now: Date = Date(timeIntervalSince1970: 1_736_942_400), // 2025-01-15 12:00 UTC
        writer: SnapshotWriter? = nil,
        receiptDirectory: URL = AttachmentStore.directory
    ) -> MoneyStore {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(secondsFromGMT: 0)!
        let start = cal.startOfDay(for: now)
        let payday = cal.date(byAdding: .day, value: 15, to: start)!
        let card = Card(name: "Main", currencyCode: "USD", tint: .violet, openingBalance: 100_000)
        let plan = SpendingPlan(limit: Money(minorUnits: 100_000, currencyCode: "USD"), start: start, end: payday, cycleOpeningCash: 100_000)
        let snapshot = MoneySnapshot(cards: [card], payments: [], bills: [], plan: plan, checkItems: [])
        return MoneyStore(snapshot: snapshot, now: now, calendar: cal, writer: writer, receiptDirectory: receiptDirectory)
    }

    @Test("Statement account numbers never override the amount")
    func statementColumnIdentity() throws {
        let rows = try CSVImporter.parse("Date,Amount,Credit Card,Description\n2026-12-01,-15.00,1234,Coffee", fractionDigits: 2).rows
        #expect(rows.map(\.minorUnits) == [1500])
        #expect(rows.first?.isMoneyIn == false)
        let yen = try CSVImporter.parse("Date,Amount (JPY)\n2026-12-01,300", fractionDigits: 2)
        #expect(yen.rows.first?.currencyCode == "JPY")
        #expect(yen.rows.first?.minorUnits == 300)
        #expect(throws: CSVImporter.ImportError.ambiguousAmounts) {
            _ = try CSVImporter.parse("Date,Amount,Transaction Amount\n2026-12-01,12,45", fractionDigits: 2)
        }
        let invalid = try CSVImporter.parse("Date,Debit,Credit\n2026-12-01,100,40", fractionDigits: 2)
        #expect(invalid.rows.isEmpty)
        #expect(invalid.skippedLines == 1)
    }

    @Test("Switching accounts retains the representable fraction")
    func currencyPrecision() {
        let model = AddPaymentModel(editing: nil, currencyCode: "GBP")
        model.input = AmountInput(money: Money(minorUnits: 75, currencyCode: "GBP"))
        model.matchCurrency("KWD")
        #expect(model.input.minorUnits == 750)
        model.input = AmountInput(money: Money(minorUnits: 15_655, currencyCode: "KWD"))
        model.matchCurrency("GBP")
        #expect(model.input.minorUnits == 1_566)
    }

    @Test("A failed receipt replacement preserves the original file and ledger")
    func receiptCommitFailure() throws {
        let disk = ToggleWriter()
        let folder = try makeIsolatedDir("replacement")
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = makeStore(writer: disk.writer, receiptDirectory: folder)
        let first = "\(UUID().uuidString).jpg"
        let second = "\(UUID().uuidString).jpg"
        try AttachmentStore.saveRawSyncedData(Data([1]), filename: first, in: folder)
        try AttachmentStore.saveRawSyncedData(Data([2]), filename: second, in: folder)
        var payment = Payment(amount: Money(minorUnits: 350, currencyCode: "USD"),
                              category: .other, cardID: store.cards[0].id, date: store.now)
        payment.attachmentFilename = first
        #expect(store.save(payment))
        disk.shouldFail = true
        payment.attachmentFilename = second
        #expect(!store.save(payment))
        #expect(store.payments.first?.attachmentFilename == first)
        #expect(disk.savedSnapshots.last?.payments.first?.attachmentFilename == first)
        #expect(AttachmentStore.loadData(filename: first, in: folder) == Data([1]))
        disk.shouldFail = false
        #expect(store.save(payment))
        #expect(AttachmentStore.loadData(filename: first, in: folder) == nil)
        #expect(AttachmentStore.loadData(filename: second, in: folder) == Data([2]))
    }

    @Test("Fresh cached rates repair pending payments without a network fetch")
    func repairCachedRate() async {
        let store = makeStore()
        let card = Card(name: "Euro", currencyCode: "EUR", tint: .ink, openingBalance: 0)
        store.cards.append(card)
        store.rates = nil
        #expect(store.save(Payment(amount: Money(minorUnits: 500, currencyCode: "EUR"),
                                   category: .other, cardID: card.id, date: store.now)))
        store.rates = RateTable(base: "USD", rates: ["EUR": 2], updatedAt: store.now)
        let success = await store.refreshRates(fetch: { throw URLError(.notConnectedToInternet) })
        #expect(success)
        #expect(store.pendingConversionCount == 0)
        #expect(store.payments.first?.planAmount.minorUnits == 250)
    }

    @Test("Deleting and undoing a payment updates all trips and cached totals")
    func tripMembershipUndo() {
        let store = makeStore()
        let payment = Payment(amount: Money(minorUnits: 800, currencyCode: "USD"),
                              category: .other, cardID: store.cards[0].id, date: store.now)
        #expect(store.save(payment))
        for name in ["Meals", "London"] {
            #expect(store.saveTripBudget(TripBudget(name: name, limit: nil, paymentIDs: [payment.id])))
        }
        #expect(store.tripSummary(store.tripBudgets[0]).spent == 800)
        store.delete(payment)
        #expect(store.tripBudgets.allSatisfy { $0.paymentIDs.isEmpty })
        #expect(store.tripSummary(store.tripBudgets[0]).spent == 0)
        store.undoLastChange()
        #expect(store.tripBudgets.allSatisfy { $0.paymentIDs == [payment.id] })
        #expect(store.tripSummary(store.tripBudgets[0]).spent == 800)
    }

    @Test("Reject oversized files and inconsistent backups before replacing data")
    func backupInputValidation() throws {
        let dir = try makeIsolatedDir("bounded")
        defer { try? FileManager.default.removeItem(at: dir) }
        let file = dir.appending(path: "oversize.json")
        try Data().write(to: file)
        let handle = try FileHandle(forWritingTo: file)
        try handle.truncate(atOffset: UInt64(LocalBackupArchive.maxArchiveBytes + 1))
        try handle.close()
        #expect(throws: LocalBackupError.fileTooLarge) { _ = try LocalBackupService.readArchive(at: file) }
        var invalid = makeStore().snapshot
        let card = invalid.cards[0]
        invalid.cards.append(card)
        #expect(throws: LocalBackupError.invalidSnapshot) { _ = try LocalBackupService.createArchive(from: invalid) }
        invalid.cards = [card]
        // A payment on a since-deleted card stays valid history; a non-positive one is corrupt.
        invalid.payments = [Payment(amount: .zero("USD"), category: .other, cardID: card.id)]
        #expect(throws: LocalBackupError.invalidSnapshot) { _ = try LocalBackupService.createArchive(from: invalid) }
    }

    @Test("Currency correction preserves the displayed major units")
    func correctOpeningCurrency() {
        let card = Card(name: "Cash", currencyCode: "GBP", tint: .violet, openingBalance: 10_000)
        let editor = CardEditorModel(card: card, defaultCurrency: "GBP")
        editor.currencyCode = "JPY"
        #expect(editor.makeCard(existing: card).openingBalance == 100)
    }

    @Test("A future statement paycheck raises the limit on the receipt day")
    func futureImportedIncome() throws {
        let store = makeStore()
        let initial = store.plan.limit.minorUnits
        let payday = try #require(store.calendar.date(byAdding: .day, value: 3, to: store.now))
        let row = ImportedRow(date: payday, minorUnits: 20_000, isMoneyIn: true, note: "Salary", category: .income)
        #expect(store.importPayments([row], into: store.cards[0].id) == 1)
        #expect(store.plan.limit.minorUnits == initial)
        let card = store.cards[0]
        #expect(store.balance(of: card).minorUnits == initial)
        #expect(store.reconcileAccount(cardID: card.id, actualBalance: store.plan.limit))
        #expect(store.cards[0].balanceAdjustments?.isEmpty != false)
        store.liveClock = { payday }
        store.refreshLiveClock()
        #expect(store.plan.limit.minorUnits == initial + 20_000)
        #expect(store.balance(of: card).minorUnits == initial + 20_000)
    }

    @Test("A salary due on the 31st returns to the 31st after February and a reload")
    func monthlyIncomeAnchorSurvivesReload() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        let january = try #require(calendar.date(from: DateComponents(year: 2025, month: 1, day: 31)))
        let store = makeStore(now: january)
        let income = RecurringIncome(name: "Salary", amount: Money(minorUnits: 500, currencyCode: "USD"),
                                     cardID: store.cards[0].id, nextExpectedDate: january)
        #expect(store.saveRecurringIncome(income))
        #expect(store.confirmRecurringIncome(id: income.id, expectedDate: january))
        let saved = try JSONDecoder().decode(MoneySnapshot.self, from: JSONEncoder().encode(store.snapshot))
        let february = try #require(saved.recurringIncomes.first?.nextExpectedDate)
        #expect(store.calendar.component(.day, from: february) == 28)
        let restarted = MoneyStore(snapshot: saved, now: february, calendar: store.calendar)
        #expect(restarted.confirmRecurringIncome(id: income.id, expectedDate: february))
        let march = try #require(restarted.recurringIncomes.first?.nextExpectedDate)
        #expect(store.calendar.component(.day, from: march) == 31)
    }

    @Test("Export rejects an archive even when only the JSON envelope exceeds its limit")
    func backupCannotExceedRestoreLimit() throws {
        let snapshot = makeStore().snapshot
        let timestamp = Date(timeIntervalSince1970: 0)
        let archive = try LocalBackupService.createArchive(from: snapshot, now: timestamp)
        #expect(throws: LocalBackupError.fileTooLarge) {
            _ = try LocalBackupService.createArchive(from: snapshot, now: timestamp, byteLimit: archive.count - 1)
        }
        #expect(try LocalBackupService.inspect(archive).cardCount == 1)
    }

    @Test("Undo preserves receipt bytes after queued main-actor cleanup")
    func undoPreservesReceipt() async throws {
        let folder = try makeIsolatedDir("undo")
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = makeStore(writer: ToggleWriter().writer, receiptDirectory: folder)
        let name = "undo-\(UUID().uuidString).jpg"
        let data = Data([1, 2, 3])
        try AttachmentStore.saveRawSyncedData(data, filename: name, in: folder)
        var payment = Payment(amount: Money(minorUnits: 200, currencyCode: "USD"),
                              category: .groceries, cardID: store.cards[0].id, date: store.now)
        payment.attachmentFilename = name
        #expect(store.save(payment))
        store.delete(payment)
        store.undoLastChange()
        await Task.yield()
        #expect(store.payments.first?.attachmentFilename == name)
        #expect(AttachmentStore.loadData(filename: name, in: folder) == data)
    }

    @Test("A full backup fails when a referenced receipt cannot be read")
    func missingReceiptFailsExport() throws {
        let dir = try makeIsolatedDir("missing")
        defer { try? FileManager.default.removeItem(at: dir) }
        let store = makeStore()
        var payment = Payment(amount: Money(minorUnits: 100, currencyCode: "USD"), category: .other, cardID: store.cards[0].id)
        payment.attachmentFilename = "missing.jpg"
        var snapshot = store.snapshot
        snapshot.payments = [payment]
        #expect(throws: LocalBackupError.invalidAttachment("missing.jpg")) {
            _ = try LocalBackupService.createArchive(from: snapshot, attachmentFolder: dir)
        }
    }

    @Test("Restore advances the cycle and discards queued taps for the replaced ledger")
    func restoreCycleAndWidgetQueue() throws {
        let dir = try makeIsolatedDir("restore-queue")
        defer { try? FileManager.default.removeItem(at: dir) }
        let source = makeStore()
        var snapshot = source.snapshot
        let preset = FavoritePayment(note: "Coffee", amount: Money(minorUnits: 450, currencyCode: "USD"), category: .eatingOut)
        snapshot.favoritePayments = [preset]
        let preview = try LocalBackupService.inspect(LocalBackupService.createArchive(from: snapshot))
        let later = try #require(source.calendar.date(byAdding: .month, value: 2, to: source.now))
        let target = makeStore(now: later)
        let queue = dir.appending(path: "queue")
        let request = PendingWidgetQuickAdd(id: UUID(), presetID: preset.id, title: preset.note, amountMinorUnits: 450,
                                            currencyCode: "USD", categoryRaw: preset.category.rawValue, requestedAt: later)
        #expect(PendingWidgetQuickAdd.enqueue(request, in: queue))
        try target.restoreFromBackup(preview, attachmentFolder: dir.appending(path: "receipts"))
        #expect(target.plan.contains(later))
        #expect(target.widgetSnapshot.cycleEnd == target.plan.end)
        #expect(target.snapshot.widgetLedgerID != nil)
        #expect(target.drainPendingWidgetQuickAdds(in: queue, isBiometricLocked: false) == 0)
        #expect(PendingWidgetQuickAdd.loadQueue(in: queue).isEmpty)
        #expect(target.payments.isEmpty)
    }

    // MARK: - Local Backup & Restore

    @Test("Local backup round-trip preserves ledger and attachments with SHA-256 verification")
    func localBackupRoundTripWithAttachments() throws {
        let dir = try makeIsolatedDir("backup-rt")
        defer { try? FileManager.default.removeItem(at: dir) }

        let store = makeStore()
        let card = store.cards[0]
        let attachmentName = "receipt-test.jpg"
        let attachmentBytes = Data([0xFF, 0xD8, 0xFF, 0xE0, 0x01, 0x02, 0x03, 0x04])
        try attachmentBytes.write(to: dir.appendingPathComponent(attachmentName))

        var payment = Payment(
            kind: .moneyOut,
            amount: Money(minorUnits: 2_500, currencyCode: "USD"),
            category: .groceries,
            cardID: card.id,
            note: "Market",
            date: store.now
        )
        payment.attachmentFilename = attachmentName
        store.save(payment)

        let archiveData = try LocalBackupService.createArchive(from: store.snapshot, attachmentFolder: dir, now: store.now)
        let preview = try LocalBackupService.inspect(archiveData)

        #expect(preview.cardCount == 1)
        #expect(preview.paymentCount == 1)
        #expect(preview.attachmentCount == 1)
        #expect(preview.attachments.first?.filename == attachmentName)
        #expect(preview.attachments.first?.data == attachmentBytes)
    }

    @Test("Local backup rejects tampered checksums and future format or schema versions")
    func localBackupRejectsTamperingAndFutureVersions() throws {
        let dir = try makeIsolatedDir("backup-reject")
        defer { try? FileManager.default.removeItem(at: dir) }

        let store = makeStore()
        let archiveData = try LocalBackupService.createArchive(from: store.snapshot, attachmentFolder: dir, now: store.now)
        let original = try JSONDecoder().decode(LocalBackupArchive.self, from: archiveData)

        // Tampered checksum
        let tampered = LocalBackupArchive(
            formatVersion: original.formatVersion,
            schemaVersion: original.schemaVersion,
            createdAt: original.createdAt,
            appVersion: original.appVersion,
            snapshotJSON: original.snapshotJSON,
            attachments: original.attachments,
            sha256: String(repeating: "0", count: 64)
        )
        let tamperedData = try JSONEncoder().encode(tampered)
        #expect(throws: LocalBackupError.corruptedIntegrity) {
            _ = try LocalBackupService.inspect(tamperedData)
        }

        // Future format version
        let futureFormat = LocalBackupArchive(
            formatVersion: LocalBackupArchive.currentFormatVersion + 1,
            schemaVersion: original.schemaVersion,
            createdAt: original.createdAt,
            appVersion: original.appVersion,
            snapshotJSON: original.snapshotJSON,
            attachments: [],
            sha256: original.sha256
        )
        #expect(throws: LocalBackupError.unsupportedBackupFormat(LocalBackupArchive.currentFormatVersion + 1)) {
            _ = try LocalBackupService.inspect(try JSONEncoder().encode(futureFormat))
        }

        // Future schema version
        let futureSchema = LocalBackupArchive(
            formatVersion: original.formatVersion,
            schemaVersion: MoneySnapshot.currentVersion + 1,
            createdAt: original.createdAt,
            appVersion: original.appVersion,
            snapshotJSON: original.snapshotJSON,
            attachments: [],
            sha256: original.sha256
        )
        #expect(throws: LocalBackupError.unsupportedLedgerSchema(MoneySnapshot.currentVersion + 1)) {
            _ = try LocalBackupService.inspect(try JSONEncoder().encode(futureSchema))
        }
    }

    @Test("Local backup restore replaces data atomically and rolls back memory + attachments on write failure")
    func localBackupRestoreAndRollback() throws {
        let backupDir = try makeIsolatedDir("backup-src")
        let liveDir = try makeIsolatedDir("backup-live")
        defer {
            try? FileManager.default.removeItem(at: backupDir)
            try? FileManager.default.removeItem(at: liveDir)
        }

        // Create source backup with one payment + attachment
        let sourceStore = makeStore()
        let sourceAttachment = "from-backup.jpg"
        let sourceBytes = Data([1, 2, 3, 4, 5])
        try sourceBytes.write(to: backupDir.appendingPathComponent(sourceAttachment))
        var sourcePayment = Payment(
            kind: .moneyOut,
            amount: Money(minorUnits: 4_200, currencyCode: "USD"),
            category: .eatingOut,
            cardID: sourceStore.cards[0].id,
            note: "Restored coffee",
            date: sourceStore.now
        )
        sourcePayment.attachmentFilename = sourceAttachment
        sourceStore.save(sourcePayment)
        let archiveData = try LocalBackupService.createArchive(from: sourceStore.snapshot, attachmentFolder: backupDir, now: sourceStore.now)
        let preview = try LocalBackupService.inspect(archiveData)

        // Prepare target store with existing data + existing attachment
        let toggle = ToggleWriter()
        let targetStore = makeStore(writer: toggle.writer)
        let existingAttachment = "existing-live.jpg"
        let existingBytes = Data([9, 8, 7])
        try existingBytes.write(to: liveDir.appendingPathComponent(existingAttachment))
        var livePayment = Payment(
            kind: .moneyOut,
            amount: Money(minorUnits: 1_100, currencyCode: "USD"),
            category: .eatingOut,
            cardID: targetStore.cards[0].id,
            note: "Original lunch",
            date: targetStore.now
        )
        livePayment.attachmentFilename = existingAttachment
        targetStore.save(livePayment)

        // 1. Fail commit -> full rollback (memory + attachment dir preserved)
        toggle.shouldFail = true
        #expect(throws: Error.self) {
            try targetStore.restoreFromBackup(preview, attachmentFolder: liveDir)
        }
        #expect(targetStore.payments.map(\.note) == ["Original lunch"])
        #expect(AttachmentStore.loadData(filename: existingAttachment, in: liveDir) == existingBytes)
        #expect(AttachmentStore.loadData(filename: sourceAttachment, in: liveDir) == nil)

        // 2. Succeed commit -> replaced cleanly
        toggle.shouldFail = false
        try targetStore.restoreFromBackup(preview, attachmentFolder: liveDir)
        #expect(targetStore.payments.map(\.note) == ["Restored coffee"])
        #expect(AttachmentStore.loadData(filename: sourceAttachment, in: liveDir) == sourceBytes)
    }

    // MARK: - C6: AppIntent Commit & Rollback

    @Test("C6: catchPayment deferred commit rolls back cleanly if background durable write fails")
    func catchPaymentDeferredCommitRollback() async {
        let toggle = ToggleWriter()
        let store = makeStore(writer: toggle.writer)

        toggle.shouldFail = true
        let priorPayments = store.payments
        let priorCheckItems = store.checkItems
        let saved = store.catchPayment(
            amount: Money(minorUnits: 1_500, currencyCode: "USD"),
            merchant: "Cafe",
            persistImmediately: false
        )
        #expect(saved == true)
        #expect(store.checkItems.count == 1)

        var threw = false
        do {
            try await store.commitInBackground()
        } catch {
            threw = true
        }
        #expect(threw)
        // Caller rolls back on throw (matching CatchBankAlertIntent / CatchApplePayIntent)
        store.payments = priorPayments
        store.checkItems = priorCheckItems
        #expect(store.checkItems.isEmpty)
    }

    // MARK: - C7: Biometric Lock & Privacy Mode Redaction

    @Test("C7: Widget snapshot and notification copy redact financial details when lock or privacy mask is enabled")
    func privacyAndLockRedaction() {
        let store = makeStore()
        let dueTomorrow = store.calendar.date(byAdding: .day, value: 2, to: store.startOfToday)!
        let added = store.addBill(Bill(name: "Secret Rent", amount: Money(minorUnits: 85_000, currencyCode: "USD"), dueDate: dueTomorrow))
        #expect(added == true)

        // Neutral notification copy when redacted
        let billReqs = Reminders.billRequests(for: store, redacted: true)
        #expect(!billReqs.isEmpty)
        for req in billReqs {
            #expect(!req.content.title.contains("Secret Rent"))
            #expect(!req.content.body.contains("850"))
        }

        let morningReq = Reminders.morningRequest(for: store, redacted: true)
        #expect(morningReq != nil)
        #expect(!(morningReq?.content.body.contains("$") ?? true))

        // Widget snapshot redaction under maskBalances
        let priorMask = UserDefaults.standard.bool(forKey: "today.maskBalances")
        let priorLock = UserDefaults.standard.bool(forKey: AppLock.storageKey)
        defer {
            UserDefaults.standard.set(priorMask, forKey: "today.maskBalances")
            UserDefaults.standard.set(priorLock, forKey: AppLock.storageKey)
        }

        UserDefaults.standard.set(false, forKey: AppLock.storageKey)
        UserDefaults.standard.set(true, forKey: "today.maskBalances")
        let redactedSnapshot = store.widgetSnapshot
        #expect(redactedSnapshot.isBiometricLockEnabled == true)
        #expect(redactedSnapshot.remainingToday == 0)
        #expect(redactedSnapshot.dailyAmount == 0)
        #expect(redactedSnapshot.nextBillName == nil)
        #expect((redactedSnapshot.goals ?? []).isEmpty)
        #expect((redactedSnapshot.upcomingSubscriptions ?? []).isEmpty)
        #expect((redactedSnapshot.quickAddPresets ?? []).isEmpty)
    }

    // MARK: - H14: Bulk Delete Integrity

    @Test("H14: Bulk delete requires matching paidOn date, prunes trip budgets, and keeps undo on write failure")
    func bulkDeleteIntegrity() {
        let toggle = ToggleWriter()
        let store = makeStore(writer: toggle.writer)
        let card = store.cards[0]

        let billDate = store.now
        var bill = Bill(name: "Internet", amount: Money(minorUnits: 5_000, currencyCode: "USD"), dueDate: billDate)
        bill.paidOn = billDate
        _ = store.addBill(bill)

        // Payment with same name & amount but DIFFERENT date must NOT reopen the paid bill
        let otherDate = store.calendar.date(byAdding: .day, value: -3, to: billDate)!
        let unrelatedPayment = Payment(
            kind: .moneyOut,
            amount: Money(minorUnits: 5_000, currencyCode: "USD"),
            category: .bills,
            cardID: card.id,
            note: "Internet",
            date: otherDate
        )
        store.save(unrelatedPayment)
        #expect(store.saveTripBudget(TripBudget(name: "Trip", limit: Money(minorUnits: 50_000, currencyCode: "USD"), paymentIDs: [unrelatedPayment.id])) == true)
        #expect(store.lastChange != nil)

        // Failing write keeps undo + payment + tripBudget link
        toggle.shouldFail = true
        let failedOutcome = store.bulkDeletePaymentsDetailed(paymentIDs: [unrelatedPayment.id])
        #expect(failedOutcome.updated == 0)
        #expect(store.payments.count == 1)
        #expect(store.lastChange != nil)
        #expect(store.tripBudgets[0].paymentIDs.contains(unrelatedPayment.id))

        // Succeeding write deletes payment, prunes tripBudget, clears undo, and leaves paid bill intact
        toggle.shouldFail = false
        let okOutcome = store.bulkDeletePaymentsDetailed(paymentIDs: [unrelatedPayment.id])
        #expect(okOutcome.updated == 1)
        #expect(store.payments.isEmpty)
        #expect(store.lastChange == nil)
        #expect(store.tripBudgets[0].paymentIDs.isEmpty)
        #expect(store.bills.first(where: { $0.id == bill.id })?.isPaid == true)
    }

    // MARK: - H15 / H16: Archived Cards & Future Recurring Income

    @Test("H15 & H16: Archived cards rejected in capture/import/reconcile and future recurring income rejected")
    func archivedCardsAndFutureIncomeRejected() {
        let store = makeStore()
        let second = Card(name: "Old", currencyCode: "USD", tint: .ink, openingBalance: 10_000)
        store.upsertCard(second)
        #expect(store.archiveCard(id: second.id) == true)

        // saveSpoken rejects archived card
        let spoken = SpokenPayment(note: "Latte", minorUnits: 500, kind: .moneyOut, category: .eatingOut, repeats: nil)
        #expect(store.saveSpoken([spoken], cardID: second.id) == false)

        // importPayments rejects archived card
        let imported = store.importPayments([ImportedRow(date: store.now, minorUnits: 500, isMoneyIn: false, note: "Latte", category: .eatingOut)], into: second.id)
        #expect(imported == 0)

        // reconcileAccount rejects archived card
        #expect(store.reconcileAccount(cardID: second.id, actualBalance: Money(minorUnits: 9_000, currencyCode: "USD")) == false)

        // confirmRecurringIncome rejects future receipt date
        let income = RecurringIncome(
            name: "Salary",
            amount: Money(minorUnits: 200_000, currencyCode: "USD"),
            cardID: store.cards[0].id,
            repeats: .monthly,
            nextExpectedDate: store.startOfToday
        )
        #expect(store.saveRecurringIncome(income) == true)
        let tomorrow = store.calendar.date(byAdding: .day, value: 1, to: store.now)!
        #expect(store.confirmRecurringIncome(id: income.id, expectedDate: store.startOfToday, receivedDate: tomorrow) == false)
    }

    // MARK: - PR #105: Widget Preset Exact Validation & H17 Deep Link

    @Test("PR #105: Widget quick-add retains request when live preset amount was edited")
    func widgetQuickAddRetainsEditedPreset() throws {
        let queueDir = try makeIsolatedDir("widget-queue")
        defer { try? FileManager.default.removeItem(at: queueDir) }

        let store = makeStore()
        var favorite = FavoritePayment(note: "Coffee", amount: Money(minorUnits: 500, currencyCode: "USD"), category: .eatingOut)
        #expect(store.saveFavorite(favorite) == true)

        let queued = PendingWidgetQuickAdd(
            id: UUID(),
            presetID: favorite.id,
            title: "Coffee",
            amountMinorUnits: 500,
            currencyCode: "USD",
            categoryRaw: SpendCategory.eatingOut.rawValue,
            requestedAt: store.now
        )
        PendingWidgetQuickAdd.enqueue(queued, in: queueDir)

        // User edits favorite amount before app drains queue
        favorite.amount = Money(minorUnits: 700, currencyCode: "USD")
        #expect(store.saveFavorite(favorite) == true)

        let drained = store.drainPendingWidgetQuickAdds(in: queueDir, isBiometricLocked: false)
        #expect(drained == 0)
        #expect(store.payments.isEmpty)
        #expect(PendingWidgetQuickAdd.loadQueue(in: queueDir).count == 1)
    }

    @Test("H17: moneyapp://plan deep link routes to Plan tab")
    func planDeepLinkRoutesToPlanTab() {
        let router = AppRouter()
        router.selectedTab = .today
        router.open(URL(string: "moneyapp://plan")!, isReady: false, locked: false)
        #expect(router.selectedTab == .today)
        router.open(URL(string: "moneyapp://plan")!, isReady: true, locked: false)
        #expect(router.selectedTab == .plan)
    }

    // MARK: - MerchantRule Wiring

    @Test("Merchant rules auto-categorize CSV imports and bank alert captures")
    func merchantRulesAppliedInImportAndCapture() {
        let store = makeStore()
        let card = store.cards[0]
        let rule = MerchantRule(merchant: "Starbucks", kind: .moneyOut, category: .eatingOut)
        #expect(store.saveMerchantRule(rule) == true)

        // CSV import with generic .other category gets categorized via rule
        let importedCount = store.importPayments([
            ImportedRow(date: store.now, minorUnits: 650, isMoneyIn: false, note: "Starbucks", category: .other)
        ], into: card.id)
        #expect(importedCount == 1)
        #expect(store.payments.last?.category == .eatingOut)

        // catchPayment uses merchant rule before fallback keyword guessing
        let caught = store.catchPayment(amount: Money(minorUnits: 700, currencyCode: "USD"), merchant: "Starbucks")
        #expect(caught == true)
        #expect(store.checkItems.last?.suggestedCategory == .eatingOut)
    }
}
