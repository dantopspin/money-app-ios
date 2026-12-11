import Foundation
import Testing
@testable import MoneyApp

@MainActor
@Suite("Loading, Error & Recovery Hardening Tests")
struct LoadingErrorRecoveryTests {
    private final class ToggleWriter: @unchecked Sendable {
        struct DiskFull: Error {}
        var shouldFail = false
        var writeCount = 0
        var writer: SnapshotWriter {
            SnapshotWriter(
                save: { [self] _ in
                    writeCount += 1
                    if shouldFail { throw DiskFull() }
                },
                remove: {}
            )
        }
    }

    private func makeStore(writer: SnapshotWriter? = nil) -> MoneyStore {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(secondsFromGMT: 0)!
        let now = Date(timeIntervalSince1970: 1_736_942_400)
        let start = cal.startOfDay(for: now)
        let end = cal.date(byAdding: .day, value: 15, to: start)!
        let card = Card(name: "Main", currencyCode: "USD", tint: .violet, openingBalance: 100_000)
        let plan = SpendingPlan(limit: Money(minorUnits: 100_000, currencyCode: "USD"), start: start, end: end, cycleOpeningCash: 100_000)
        let snapshot = MoneySnapshot(cards: [card], payments: [], bills: [], plan: plan, checkItems: [])
        return MoneyStore(snapshot: snapshot, now: now, calendar: cal, writer: writer)
    }

    // MARK: - 1. Backup Creation Cancellation, Failure, Mutual Exclusion & Stale Tokens

    @Test("Backup state: cancellation clears busy state, export failure stays isolated from restore, and retry works")
    func backupCreationCancellationAndFailureIsolation() {
        var state = LocalBackupState()

        let token1 = state.beginCreateBackup()
        #expect(token1 != nil)
        #expect(state.operation.isCreatingBackup)

        // Cancel clears busy state (never stuck)
        state.cancelActiveOperation()
        #expect(!state.operation.isBusy)

        // Stale completion from cancelled token1 is ignored
        state.finishCreateBackup(token: token1!, result: .failure(LocalBackupError.writeBlocked))
        if case .idle = state.exportState {} else {
            Issue.record("Stale cancelled export completion should not mutate exportState")
        }

        // Start retry -> fails -> isolated to exportState, restoreState stays .idle
        let token2 = state.beginCreateBackup()
        #expect(token2 != nil)
        state.finishCreateBackup(token: token2!, result: .failure(LocalBackupError.writeBlocked))
        #expect(!state.operation.isBusy)
        if case .failed = state.exportState {} else {
            Issue.record("Expected exportState.failed")
        }
        if case .idle = state.restoreState {} else {
            Issue.record("Export failure must not overwrite restoreState")
        }

        // Retry succeeds immediately without reopening Settings
        let token3 = state.beginCreateBackup()
        #expect(token3 != nil)
        state.finishCreateBackup(token: token3!, result: .success(LocalBackupFile(data: Data([1, 2, 3]))))
        #expect(!state.operation.isBusy)
        if case .ready = state.exportState {} else {
            Issue.record("Expected exportState.ready after retry")
        }
    }

    @Test("Backup state: conflicting backup and restore operations are mutually exclusive and stale verify results are ignored")
    func backupRestoreMutualExclusionAndStaleVerify() throws {
        let store = makeStore()
        let archiveData = try LocalBackupService.createArchive(from: store.snapshot, now: store.now)
        let preview = try LocalBackupService.inspect(archiveData)

        var state = LocalBackupState()

        // While creating backup, restore verification and restore commit are refused
        let exportToken = state.beginCreateBackup()
        #expect(exportToken != nil)
        #expect(state.beginVerifyRestore() == nil)
        #expect(state.beginRestore() == nil)
        state.cancelActiveOperation()

        // While verifying restore, creating backup and starting restore are refused
        let verifyToken1 = state.beginVerifyRestore()
        #expect(verifyToken1 != nil)
        #expect(state.beginCreateBackup() == nil)
        #expect(state.beginRestore() == nil)

        // Cancel and start a newer verification; stale token1 completion is ignored
        state.cancelActiveOperation()
        let verifyToken2 = state.beginVerifyRestore()
        #expect(verifyToken2 != nil)
        state.finishVerifyRestore(token: verifyToken1!, result: .failure(LocalBackupError.corruptedIntegrity))
        #expect(state.operation == .verifyingRestore(verifyToken2!))

        // Valid completion enters preview; restore can now begin
        state.finishVerifyRestore(token: verifyToken2!, result: .success(preview))
        #expect(!state.operation.isBusy)
        #expect(state.restoreState.preview?.cardCount == 1)

        let started = state.beginRestore()
        #expect(started != nil)
        #expect(state.beginCreateBackup() == nil)
        state.finishRestore(result: .success(preview.paymentCount))
        #expect(!state.operation.isBusy)
        if case .restored(let count) = state.restoreState {
            #expect(count == 0)
        } else {
            Issue.record("Expected restoreState.restored")
        }
    }

    // MARK: - 2. CSV Import Commit Failure, Preview Preservation, Retry & Duplicate Protection

    @Test("Import: commit failure preserves parsed preview, retries cleanly, and prevents duplicate imports")
    func importCommitFailurePreservesPreviewAndRetriesWithoutDuplicates() {
        let toggle = ToggleWriter()
        let store = makeStore(writer: toggle.writer)
        let card = store.cards[0]

        let row = ImportedRow(date: store.now, minorUnits: 1_250, isMoneyIn: false, note: "Bakery", category: .groceries)
        let parsed = CSVImporter.Result(rows: [row], skippedLines: 0)

        // 1. Disk write fails -> ImportPhase enters .commitFailed (NOT .failed read error, NOT .imported)
        toggle.shouldFail = true
        let failedCount = store.importPayments(parsed.rows, into: card.id)
        let phaseAfterFail = ImportPhase.afterCommit(
            result: parsed,
            count: failedCount,
            expected: 1,
            hasSaveError: store.saveError != nil
        )
        #expect(failedCount == 0)
        #expect(!phaseAfterFail.isImported)
        #expect(phaseAfterFail.previewResult?.rows.count == 1)
        #expect(phaseAfterFail.commitError != nil)
        #expect(phaseAfterFail.canCommit)
        #expect(store.payments.isEmpty)

        // 2. Retry succeeds without re-picking file
        toggle.shouldFail = false
        let retryCount = store.importPayments(parsed.rows, into: card.id)
        let phaseAfterRetry = ImportPhase.afterCommit(
            result: parsed,
            count: retryCount,
            expected: 1,
            hasSaveError: store.saveError != nil
        )
        #expect(retryCount == 1)
        #expect(phaseAfterRetry.isImported)
        #expect(phaseAfterRetry.importedCount == 1)
        #expect(store.payments.count == 1)

        // 3. Re-importing same rows skips duplicates (0 new rows)
        let dupEligible = store.newImportRows(parsed.rows, currencyCode: card.currencyCode, cardID: card.id)
        #expect(dupEligible.isEmpty)
        let dupImportCount = store.importPayments(parsed.rows, into: card.id)
        #expect(dupImportCount == 0)
        #expect(store.payments.count == 1)
    }

    // MARK: - 3. Receipt Recognition Cancellation & Stale Callbacks

    @Test("ReceiptScanState: cancellation resets to idle and stale token callbacks are ignored")
    func receiptScanCancellationAndStaleCallbacks() {
        let token1 = UUID()
        let token2 = UUID()
        var state: ReceiptScanState = .reading(token1)
        #expect(state.isReading)

        // Supersede with a newer scan token
        state = .reading(token2)
        // Stale token1 failure or result must be ignored
        state.finish(token: token1, result: .failed)
        #expect(state == .reading(token2))

        // Active token2 completes cleanly
        let reading = ReceiptReading(merchant: "Market", total: 1_500, isTotalConfident: true, currencyCode: "USD", currencyIsAmbiguous: false, date: nil, dateIsAmbiguous: false)
        state.finish(token: token2, result: .ready(reading))
        #expect(state.reading == reading)

        // Late callback from token1 cannot clobber ready reading
        state.finish(token: token1, result: .failed)
        #expect(state.reading == reading)
    }

    // MARK: - 4. Voice Recognition Localized Status & Stale Callback Protection

    @Test("Voice: status messages resolve in active locale and stale session callbacks are ignored")
    func voiceStatusLocalizationAndStaleCallbacks() {
        for lang in ["en", "ru", "kk"] {
            let locale = Locale(identifier: lang)
            let denied = TranscriptView.statusMessage(for: .denied, locale: locale)
            let interrupted = TranscriptView.statusMessage(for: .interrupted, locale: locale)
            let unrecognized = TranscriptView.statusMessage(for: .unrecognized, locale: locale)
            let unavailable = TranscriptView.statusMessage(for: .unavailable, locale: locale)
            #expect(!denied.isEmpty)
            #expect(!interrupted.isEmpty)
            #expect(!unrecognized.isEmpty)
            #expect(!unavailable.isEmpty)
        }
        // Verify Russian message actually differs from English
        let enInterrupted = TranscriptView.statusMessage(for: .interrupted, locale: Locale(identifier: "en"))
        let ruInterrupted = TranscriptView.statusMessage(for: .interrupted, locale: Locale(identifier: "ru"))
        let kkInterrupted = TranscriptView.statusMessage(for: .interrupted, locale: Locale(identifier: "kk"))
        #expect(enInterrupted != ruInterrupted)
        #expect(enInterrupted != kkInterrupted)
        #expect(ruInterrupted != kkInterrupted)

        // Stale recognition callback with non-matching session ID must be ignored
        let capture = SpeechCapture(locale: Locale(identifier: "en_US"))
        capture.receiveRecognition(session: UUID(), text: "stale coffee 5", isFinal: true, failed: false)
        #expect(capture.transcript.isEmpty)
        #expect(capture.status == .idle)
    }

    // MARK: - 5. Storage Recovery Safeguards & Exchange Rate Non-Duplication

    @Test("Storage recovery: blocked store never resets to first run on retry and preserves loadFailure metadata")
    func storageRecoveryPreservesBlockedStateOnRetry() {
        let failure = MoneyStore.LoadFailure(reason: "Backup is newer", keptAs: "money-damaged-2026.json", needsNewerApp: true)
        let store = MoneyStore(snapshot: .empty(currencyCode: "USD", now: .now, calendar: .current), loadFailure: failure)
        #expect(store.isWriteBlocked)
        #expect(store.loadFailure == failure)

        // Without a writable recovery, retryLoad on an in-memory blocked store leaves it safely blocked
        store.retryLoad()
        #expect(store.isWriteBlocked)
        #expect(store.loadFailure?.keptAs == "money-damaged-2026.json")
        #expect(store.loadFailure?.needsNewerApp == true)
    }

    @Test("Exchange rates: concurrent refreshRates calls do not trigger duplicate network fetches")
    func concurrentExchangeRateRefreshDeduplicates() async {
        final class Counter: @unchecked Sendable { var value = 0 }
        let store = makeStore()
        store.rates = nil
        let now = store.now
        let counter = Counter()

        async let first: Bool = store.refreshRates(force: true) {
            counter.value += 1
            try await Task.sleep(for: .milliseconds(40))
            return RateTable(base: "USD", rates: ["EUR": Decimal(string: "0.92")!], updatedAt: now)
        }
        // Yield briefly so `first` sets `isRefreshingExchangeRates = true`
        await Task.yield()
        let second = await store.refreshRates(force: true) {
            counter.value += 1
            return RateTable(base: "USD", rates: ["EUR": Decimal(string: "0.91")!], updatedAt: now)
        }
        let firstResult = await first

        #expect(firstResult == true)
        #expect(second == false)
        #expect(counter.value == 1)
        #expect(!store.isRefreshingExchangeRates)
        #expect(!store.exchangeRateRefreshFailed)
    }

    @Test("Restore failure preserves verified preview for a confirmed retry")
    func restoreFailureRetainsPreview() throws {
        let store = makeStore()
        let archive = try LocalBackupService.createArchive(from: store.snapshot, now: store.now)
        let preview = try LocalBackupService.inspect(archive)
        var state = LocalBackupState()
        let rawToken = state.beginVerifyRestore()
        let token = try #require(rawToken)
        state.finishVerifyRestore(token: token, result: .success(preview))
        #expect(state.beginRestore() != nil)
        state.finishRestore(result: .failure(LocalBackupError.writeBlocked))
        #expect(!state.operation.isBusy)
        #expect(state.restoreState.preview?.cardCount == preview.cardCount)
        #expect(state.beginRestore() != nil)
        state.finishRestore(result: .success(preview.paymentCount))
        #expect(state.restoreState.preview == nil)
    }

    @Test("Receipt manual entry waits for dismissal and is cancelled by privacy lock")
    func receiptManualEntryHandoff() {
        let router = AppRouter()
        router.presentSnap()
        router.requestManualEntryFromReceipt()
        #expect(router.sheet == nil)
        #expect(router.pendingManualEntry)
        #expect(router.completeManualEntryHandoff(isReady: true, locked: false))
        #expect(router.sheet == .add(source: nil))
        #expect(!router.completeManualEntryHandoff(isReady: true, locked: false))

        router.presentSnap()
        router.requestManualEntryFromReceipt()
        router.clearForLock()
        #expect(!router.completeManualEntryHandoff(isReady: true, locked: false))
        #expect(router.sheet == nil)

        router.presentSnap()
        router.requestManualEntryFromReceipt()
        #expect(!router.completeManualEntryHandoff(isReady: true, locked: true))
        #expect(router.sheet == nil)
    }


    @Test func fullBackupRejectsMissingReceiptAndBoundsImportedFileRead() throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = makeStore()
        var payment = Payment(amount: Money(minorUnits: 100, currencyCode: "USD"), category: .groceries, cardID: store.cards[0].id, date: store.now)
        payment.attachmentFilename = "missing.jpg"
        var snapshot = store.snapshot
        snapshot.payments.append(payment)
        #expect(throws: LocalBackupError.invalidAttachment("missing.jpg")) {
            _ = try LocalBackupService.createArchive(from: snapshot, attachmentFolder: folder)
        }
        let file = folder.appending(path: "test.json")
        try Data([1, 2, 3]).write(to: file)
        #expect(try LocalBackupService.readArchive(at: file, maximumBytes: 3) == Data([1, 2, 3]))
        #expect(throws: LocalBackupError.fileTooLarge) {
            _ = try LocalBackupService.readArchive(at: file, maximumBytes: 2)
        }
    }

}
