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

    @Test func temporaryBackupCleanupRemovesOnlyKoppiBackupFiles() throws {
        let dir = FileManager.default.temporaryDirectory
        let tempBackup = dir.appending(path: "Koppi-Backup-Test-\(UUID().uuidString).json")
        let unrelated = dir.appending(path: "unrelated-\(UUID().uuidString).txt")
        try Data("{}".utf8).write(to: tempBackup)
        try Data("keep".utf8).write(to: unrelated)
        defer {
            try? FileManager.default.removeItem(at: tempBackup)
            try? FileManager.default.removeItem(at: unrelated)
        }

        LocalBackupService.cleanupTemporaryBackups()
        #expect(!FileManager.default.fileExists(atPath: tempBackup.path(percentEncoded: false)))
        #expect(FileManager.default.fileExists(atPath: unrelated.path(percentEncoded: false)))
    }
}
