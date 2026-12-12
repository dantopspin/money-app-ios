import CryptoKit
import Foundation
import Testing
import UIKit
@testable import MoneyApp

@MainActor
struct PreReleaseIntegrityTests {
    private struct DiskFull: Error {}

    private func makeJPEGData() -> Data {
        let renderer = UIGraphicsImageRenderer(size: CGSize(width: 16, height: 16))
        let image = renderer.image { ctx in
            UIColor.systemIndigo.setFill()
            ctx.fill(CGRect(x: 0, y: 0, width: 16, height: 16))
        }
        return image.jpegData(compressionQuality: 0.8)!
    }

    private func makeBaseSnapshot() -> (MoneySnapshot, Card, Date) {
        let now = Date(timeIntervalSince1970: 1_760_000_000)
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(secondsFromGMT: 0)!
        let card = Card(name: "Main", currencyCode: "USD", tint: .violet, openingBalance: 100_000, isSpendable: true)
        let plan = SpendingPlan(
            limit: Money(minorUnits: 100_000, currencyCode: "USD"),
            start: now,
            end: cal.date(byAdding: .day, value: 14, to: now)!,
            cycleOpeningCash: 100_000
        )
        let snapshot = MoneySnapshot(cards: [card], payments: [], bills: [], plan: plan, checkItems: [])
        return (snapshot, card, now)
    }

    /// Wraps a mutated snapshot into a checksum-valid archive so tests specifically exercise
    /// semantic validation rather than SHA-256 tamper rejection.
    private func packChecksumValidArchive(
        snapshot: MoneySnapshot,
        attachments: [LocalBackupArchive.AttachmentEntry] = []
    ) throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        let snapshotJSON = try encoder.encode(snapshot)
        var hasher = SHA256()
        hasher.update(data: Data("koppi-backup-v\(LocalBackupArchive.currentFormatVersion)-schema-\(snapshot.version):".utf8))
        hasher.update(data: snapshotJSON)
        for entry in attachments.sorted(by: { $0.filename < $1.filename }) {
            hasher.update(data: Data("|\(entry.filename):\(entry.sha256)".utf8))
        }
        let digest = hasher.finalize().map { String(format: "%02x", $0) }.joined()
        let archive = LocalBackupArchive(
            formatVersion: LocalBackupArchive.currentFormatVersion,
            schemaVersion: snapshot.version,
            createdAt: .now,
            appVersion: "1.0",
            snapshotJSON: snapshotJSON,
            attachments: attachments,
            sha256: digest
        )
        return try encoder.encode(archive)
    }

    @Test func backupInspectRejectsSemanticViolationsAndPreservesHistoricalDeletedCards() throws {
        let (base, card, now) = makeBaseSnapshot()

        // 1. Duplicate payment ID rejected
        var dupSnap = base
        let sharedID = UUID()
        dupSnap.payments = [
            Payment(id: sharedID, amount: Money(minorUnits: 500, currencyCode: "USD"), category: .groceries, cardID: card.id, date: now),
            Payment(id: sharedID, amount: Money(minorUnits: 600, currencyCode: "USD"), category: .groceries, cardID: card.id, date: now),
        ]
        #expect(throws: LocalBackupError.invalidSnapshot) {
            _ = try LocalBackupService.inspect(try packChecksumValidArchive(snapshot: dupSnap))
        }

        // 2. Non-ISO currency code rejected
        var badCurrency = base
        badCurrency.payments = [
            Payment(amount: Money(minorUnits: 500, currencyCode: "ZZZ"), category: .groceries, cardID: card.id, date: now)
        ]
        #expect(throws: LocalBackupError.invalidSnapshot) {
            _ = try LocalBackupService.inspect(try packChecksumValidArchive(snapshot: badCurrency))
        }

        // 3. Non-positive payment amount rejected
        var badAmount = base
        badAmount.payments = [
            Payment(amount: Money(minorUnits: -100, currencyCode: "USD"), category: .groceries, cardID: card.id, date: now)
        ]
        #expect(throws: LocalBackupError.invalidSnapshot) {
            _ = try LocalBackupService.inspect(try packChecksumValidArchive(snapshot: badAmount))
        }

        // 4. Self-transfer (.move with destinationCardID == cardID) rejected
        var selfMove = base
        selfMove.payments = [
            Payment(kind: .move, amount: Money(minorUnits: 500, currencyCode: "USD"), category: .other, cardID: card.id, date: now, destinationCardID: card.id)
        ]
        #expect(throws: LocalBackupError.invalidSnapshot) {
            _ = try LocalBackupService.inspect(try packChecksumValidArchive(snapshot: selfMove))
        }

        // 5. Missing bundled attachment rejected
        var missingAttachment = base
        var pWithReceipt = Payment(amount: Money(minorUnits: 500, currencyCode: "USD"), category: .groceries, cardID: card.id, date: now)
        pWithReceipt.attachmentFilename = "missing-receipt.jpg"
        missingAttachment.payments = [pWithReceipt]
        #expect(throws: LocalBackupError.invalidAttachment("missing-receipt.jpg")) {
            _ = try LocalBackupService.inspect(try packChecksumValidArchive(snapshot: missingAttachment))
        }

        // 6. Legitimate historical payment whose originating card was later removed IS accepted
        var historical = base
        let deletedCardID = UUID()
        historical.payments = [
            Payment(amount: Money(minorUnits: 1200, currencyCode: "USD"), category: .groceries, cardID: deletedCardID, date: now)
        ]
        let preview = try LocalBackupService.inspect(try packChecksumValidArchive(snapshot: historical))
        #expect(preview.paymentCount == 1)
    }

    @Test func boundedArchiveReaderEnforcesExactBoundaryAndRejectsOversizedFiles() throws {
        let dir = FileManager.default.temporaryDirectory.appending(path: "BoundedRead-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }

        let exactURL = dir.appending(path: "exact.json")
        let exactData = Data(repeating: 0x41, count: 1024)
        try exactData.write(to: exactURL)
        #expect(try LocalBackupService.readArchive(at: exactURL, maximumBytes: 1024) == exactData)

        let overURL = dir.appending(path: "over.json")
        try Data(repeating: 0x42, count: 1025).write(to: overURL)
        #expect(throws: LocalBackupError.fileTooLarge) {
            _ = try LocalBackupService.readArchive(at: overURL, maximumBytes: 1024)
        }
    }

    @Test func failedBackupRestoreDoesNotPruneUndoAttachmentAndRollsBackCleanly() throws {
        let dir = FileManager.default.temporaryDirectory.appending(path: "RestoreRollback-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }

        let (base, card, now) = makeBaseSnapshot()
        let receiptFile = try AttachmentStore.saveImageData(makeJPEGData(), in: dir, protectInFlight: false)
        var payment = Payment(amount: Money(minorUnits: 900, currencyCode: "USD"), category: .groceries, cardID: card.id, date: now)
        payment.attachmentFilename = receiptFile
        var initialSnap = base
        initialSnap.payments = [payment]

        let store = MoneyStore(
            snapshot: initialSnap,
            now: now,
            calendar: Calendar(identifier: .gregorian),
            writer: SnapshotWriter(save: { _ in throw DiskFull() }, remove: {})
        )

        // Delete payment into Undo window, then attempt a failing restore
        store.delete(payment)
        let incomingArchive = try LocalBackupService.createArchive(from: base, attachmentFolder: dir)
        let preview = try LocalBackupService.inspect(incomingArchive)

        #expect(throws: DiskFull.self) {
            try store.restoreFromBackup(preview, attachmentFolder: dir)
        }
        // Receipt file must still exist on disk after failed restore rollback
        #expect(AttachmentStore.loadData(filename: receiptFile, in: dir) != nil)
    }

    @Test func temporaryBackupCleanupPreservesFreshSharesAndRemovesStaleBackups() throws {
        let dir = FileManager.default.temporaryDirectory.appending(path: "TempBackupCleanup-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }

        let now = Date()
        let fresh = try LocalBackupFile.writeTemporaryExport(data: Data("{}".utf8), now: now, in: dir)
        let concurrent = try LocalBackupFile.writeTemporaryExport(data: Data("{}".utf8), now: now, in: dir)
        #expect(fresh.lastPathComponent != concurrent.lastPathComponent)

        let stale = dir.appending(path: "Koppi-Backup-Stale.json")
        try Data("{}".utf8).write(to: stale)
        try FileManager.default.setAttributes([.modificationDate: now.addingTimeInterval(-7200)], ofItemAtPath: stale.path(percentEncoded: false))

        let unrelated = dir.appending(path: "unrelated.txt")
        try Data("keep".utf8).write(to: unrelated)
        try FileManager.default.setAttributes([.modificationDate: now.addingTimeInterval(-7200)], ofItemAtPath: unrelated.path(percentEncoded: false))

        LocalBackupService.cleanupTemporaryBackups(olderThan: 3600, now: now, in: dir)
        #expect(FileManager.default.fileExists(atPath: fresh.path(percentEncoded: false)))
        #expect(FileManager.default.fileExists(atPath: concurrent.path(percentEncoded: false)))
        #expect(!FileManager.default.fileExists(atPath: stale.path(percentEncoded: false)))
        #expect(FileManager.default.fileExists(atPath: unrelated.path(percentEncoded: false)))
    }

    @Test func backupExportInspectRestoreRoundTripSymmetryAndSemanticParity() throws {
        let dir = FileManager.default.temporaryDirectory.appending(path: "RoundTrip-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }

        let (base, card1, now) = makeBaseSnapshot()
        let card2 = Card(name: "Savings", currencyCode: "EUR", tint: .mint, openingBalance: 50_000, isSpendable: false)
        let receipt = try AttachmentStore.saveImageData(makeJPEGData(), in: dir, protectInFlight: false)
        var expense = Payment(amount: Money(minorUnits: 2500, currencyCode: "USD"), category: .groceries, cardID: card1.id, date: now)
        expense.attachmentFilename = receipt
        let move = Payment(
            kind: .move,
            amount: Money(minorUnits: 10_000, currencyCode: "USD"),
            category: .other,
            cardID: card1.id,
            date: now,
            destinationCardID: card2.id,
            destinationAmount: Money(minorUnits: 9200, currencyCode: "EUR")
        )
        let historicalDeletedCard = Payment(amount: Money(minorUnits: 800, currencyCode: "KZT"), category: .other, cardID: UUID(), date: now)
        let zeroValueThing = OwnedThing(name: "Old laptop", value: Money(minorUnits: 0, currencyCode: "USD"))

        var rich = base
        rich.cards = [card1, card2]
        rich.payments = [expense, move, historicalDeletedCard]
        rich.things = [zeroValueThing]

        // 1. Export -> inspect -> restore round trip succeeds with exact parity
        let archiveData = try LocalBackupService.createArchive(from: rich, attachmentFolder: dir, now: now)
        let preview = try LocalBackupService.inspect(archiveData)
        #expect(preview.cardCount == 2)
        #expect(preview.paymentCount == 3)
        #expect(preview.attachmentCount == 1)

        let destDir = FileManager.default.temporaryDirectory.appending(path: "RoundTripDest-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: destDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: destDir) }

        final class SnapshotBox: @unchecked Sendable { var value: MoneySnapshot? }
        let persistedBox = SnapshotBox()
        let targetStore = MoneyStore(
            snapshot: base,
            now: now,
            calendar: Calendar(identifier: .gregorian),
            writer: SnapshotWriter(save: { persistedBox.value = $0 }, remove: {})
        )
        try targetStore.restoreFromBackup(preview, attachmentFolder: destDir)
        #expect(targetStore.payments.count == 3)
        #expect(targetStore.cards.count == 2)
        #expect(targetStore.things.first?.value.minorUnits == 0)
        #expect(persistedBox.value?.payments.count == 3)
        #expect(AttachmentStore.loadData(filename: receipt, in: destDir) != nil)

        // 2. Semantic parity: createArchive rejects invalid snapshots just like inspect
        var bad = rich
        bad.payments.append(Payment(amount: Money(minorUnits: 500, currencyCode: "ZZZ"), category: .groceries, cardID: card1.id, date: now))
        #expect(throws: LocalBackupError.invalidSnapshot) {
            _ = try LocalBackupService.createArchive(from: bad, attachmentFolder: dir, now: now)
        }
    }

    @Test func backupCreateAndReadRespondCooperativelyToTaskCancellation() async throws {
        let dir = FileManager.default.temporaryDirectory.appending(path: "CancelBackup-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }

        let (base, card, now) = makeBaseSnapshot()
        let receipt = try AttachmentStore.saveImageData(makeJPEGData(), in: dir, protectInFlight: false)
        var snap = base
        var payment = Payment(amount: Money(minorUnits: 500, currencyCode: "USD"), category: .groceries, cardID: card.id, date: now)
        payment.attachmentFilename = receipt
        snap.payments = [payment]

        let cancelledCreate = Task.detached {
            withUnsafeCurrentTask { $0?.cancel() }
            return try LocalBackupService.createArchive(from: snap, attachmentFolder: dir, now: now)
        }
        await #expect(throws: CancellationError.self) {
            _ = try await cancelledCreate.value
        }

        let fileURL = dir.appending(path: "sample.json")
        try Data(repeating: 0x55, count: 4096).write(to: fileURL)
        let cancelledRead = Task.detached {
            withUnsafeCurrentTask { $0?.cancel() }
            return try LocalBackupService.readArchive(at: fileURL)
        }
        await #expect(throws: CancellationError.self) {
            _ = try await cancelledRead.value
        }
    }

    @Test func backupConfirmationRequiresExactArchiveDigestIdentity() throws {
        let (base, card, now) = makeBaseSnapshot()
        var snapB = base
        snapB.payments = [Payment(amount: Money(minorUnits: 700, currencyCode: "USD"), category: .groceries, cardID: card.id, date: now)]

        let previewA = try LocalBackupService.inspect(try LocalBackupService.createArchive(from: base, now: now))
        let previewB = try LocalBackupService.inspect(try LocalBackupService.createArchive(from: snapB, now: now))
        #expect(previewA.archiveDigest != previewB.archiveDigest)

        var state = LocalBackupState()
        let rawToken = state.beginVerifyRestore()
        let token = try #require(rawToken)
        state.finishVerifyRestore(token: token, result: .success(previewA))

        // Mismatched digest is rejected
        #expect(state.beginRestore(expectedDigest: previewB.archiveDigest) == nil)
        #expect(state.operation == .idle)

        // Matching digest starts restore
        let started = state.beginRestore(expectedDigest: previewA.archiveDigest)
        #expect(started?.archiveDigest == previewA.archiveDigest)
        #expect(state.operation == .restoring)

        // Failed restore preserves preview and allows retry with exact digest
        state.finishRestore(result: .failure(DiskFull()))
        #expect(state.operation == .idle)
        #expect(state.beginRestore(expectedDigest: previewA.archiveDigest)?.archiveDigest == previewA.archiveDigest)
    }

    @Test func restoreRollbackRestoresOverwrittenAttachmentsAndRemovesStagedFilesOnCommitFailure() throws {
        let dir = FileManager.default.temporaryDirectory.appending(path: "RestoreOverwriteRollback-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }

        let (base, card, now) = makeBaseSnapshot()
        let originalData = Data("original-receipt-bytes".utf8)
        let incomingOverwriteData = Data("incoming-overwrite-bytes".utf8)
        let incomingNewData = Data("incoming-new-bytes".utf8)
        let sharedName = "shared-receipt.jpg"
        let newName = "new-receipt.jpg"

        try AttachmentStore.saveRawSyncedData(originalData, filename: sharedName, in: dir)

        var priorSnap = base
        var p1 = Payment(amount: Money(minorUnits: 500, currencyCode: "USD"), category: .groceries, cardID: card.id, date: now)
        p1.attachmentFilename = sharedName
        priorSnap.payments = [p1]

        var incomingSnap = base
        var p2 = Payment(amount: Money(minorUnits: 900, currencyCode: "USD"), category: .groceries, cardID: card.id, date: now)
        p2.attachmentFilename = sharedName
        var p3 = Payment(amount: Money(minorUnits: 1200, currencyCode: "USD"), category: .groceries, cardID: card.id, date: now)
        p3.attachmentFilename = newName
        incomingSnap.payments = [p2, p3]

        let incomingDir = FileManager.default.temporaryDirectory.appending(path: "IncomingSrc-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: incomingDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: incomingDir) }
        try AttachmentStore.saveRawSyncedData(incomingOverwriteData, filename: sharedName, in: incomingDir)
        try AttachmentStore.saveRawSyncedData(incomingNewData, filename: newName, in: incomingDir)

        let archive = try LocalBackupService.createArchive(from: incomingSnap, attachmentFolder: incomingDir, now: now)
        let preview = try LocalBackupService.inspect(archive)

        let store = MoneyStore(
            snapshot: priorSnap,
            now: now,
            calendar: Calendar(identifier: .gregorian),
            writer: SnapshotWriter(save: { _ in throw DiskFull() }, remove: {})
        )

        #expect(throws: DiskFull.self) {
            try store.restoreFromBackup(preview, attachmentFolder: dir)
        }
        // Ledger rolled back, overwritten original restored, newly staged file deleted
        #expect(store.payments.count == 1)
        #expect(AttachmentStore.loadData(filename: sharedName, in: dir) == originalData)
        #expect(AttachmentStore.loadData(filename: newName, in: dir) == nil)
    }

    @Test func backupExportAndInspectPerformanceOnRepresentativeLedger() throws {
        let dir = FileManager.default.temporaryDirectory.appending(path: "BackupPerf-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }

        let (base, card, now) = makeBaseSnapshot()
        let jpeg = makeJPEGData()
        var snap = base
        var payments: [Payment] = []
        payments.reserveCapacity(1_000)
        for i in 0..<1_000 {
            var p = Payment(
                amount: Money(minorUnits: 500 + (i % 5000), currencyCode: "USD"),
                category: .groceries,
                cardID: card.id,
                date: now.addingTimeInterval(Double(-i * 3600))
            )
            if i < 20 {
                p.attachmentFilename = try AttachmentStore.saveImageData(jpeg, in: dir, protectInFlight: false)
            }
            payments.append(p)
        }
        snap.payments = payments

        let clock = ContinuousClock()
        var archiveData = Data()
        let createElapsed = try clock.measure {
            archiveData = try LocalBackupService.createArchive(from: snap, attachmentFolder: dir, now: now)
        }
        var preview: LocalBackupPreview?
        let inspectElapsed = try clock.measure {
            preview = try LocalBackupService.inspect(archiveData)
        }

        let createMs = Double(createElapsed.components.seconds) * 1000.0 + Double(createElapsed.components.attoseconds) / 1e15
        let inspectMs = Double(inspectElapsed.components.seconds) * 1000.0 + Double(inspectElapsed.components.attoseconds) / 1e15
        print(String(format: "[BackupPerf] 1000 payments + 20 receipts (%d bytes): create=%.2fms inspect=%.2fms", archiveData.count, createMs, inspectMs))
        #expect(preview?.paymentCount == 1_000)
        #expect(preview?.attachmentCount == 20)
        #expect(createMs < 2_000)
        #expect(inspectMs < 2_000)
    }
}
