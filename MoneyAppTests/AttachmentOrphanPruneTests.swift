import Foundation
import Testing
import UIKit
@testable import MoneyApp

@MainActor
struct AttachmentOrphanPruneTests {
    private func makeJPEGData() -> Data {
        let renderer = UIGraphicsImageRenderer(size: CGSize(width: 16, height: 16))
        let image = renderer.image { ctx in
            UIColor.systemPurple.setFill()
            ctx.fill(CGRect(x: 0, y: 0, width: 16, height: 16))
        }
        return image.jpegData(compressionQuality: 0.8)!
    }

    private func makeTempFolder() throws -> URL {
        let url = FileManager.default.temporaryDirectory.appending(path: "AttachPruneTest-\(UUID().uuidString)", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    private func makeStore() -> MoneyStore {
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
        return MoneyStore(
            snapshot: snapshot,
            now: now,
            calendar: cal,
            writer: SnapshotWriter(save: { _ in }, remove: {})
        )
    }

    @Test func inFlightReceiptSavedAsyncSurvivesConcurrentOrphanPrune() async throws {
        let folder = try makeTempFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = makeStore()
        let imageData = makeJPEGData()

        // Plant a genuine orphan and an async in-flight receipt (not yet committed to store.payments)
        let orphan = try AttachmentStore.saveImageData(imageData, in: folder, protectInFlight: false)
        let inFlight = try await AttachmentStore.saveImageDataAsync(imageData, in: folder, protectInFlight: true)
        defer { AttachmentStore.releaseInFlight(inFlight) }

        #expect(AttachmentStore.isProtectedInFlight(inFlight))
        #expect(!AttachmentStore.isProtectedInFlight(orphan))

        let removed = await store.runAttachmentOrphanPrune(in: folder)
        #expect(removed == 1)
        #expect(AttachmentStore.loadData(filename: orphan, in: folder) == nil)
        #expect(AttachmentStore.loadData(filename: inFlight, in: folder) != nil)

        // Commit payment referencing the in-flight receipt and release in-flight lease
        var payment = Payment(amount: Money(minorUnits: 1200, currencyCode: "USD"), category: .groceries, cardID: store.cards[0].id)
        payment.attachmentFilename = inFlight
        #expect(store.save(payment))
        AttachmentStore.releaseInFlight(inFlight)

        // Subsequent prune still keeps the now-committed receipt
        let removedAfterCommit = await store.runAttachmentOrphanPrune(in: folder)
        #expect(removedAfterCommit == 0)
        #expect(AttachmentStore.loadData(filename: inFlight, in: folder) != nil)
    }

    @Test func staleCleanupSnapshotCannotDeleteNewlyCommittedAttachment() async throws {
        let folder = try makeTempFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = makeStore()
        let imageData = makeJPEGData()

        // File already exists on disk before payment is added to store.payments
        let newlyCommitted = try AttachmentStore.saveImageData(imageData, in: folder, protectInFlight: false)

        // Simulate payment committing AFTER directory listing finished but BEFORE deletion executes
        let removed = await store.runAttachmentOrphanPrune(in: folder) {
            var payment = Payment(amount: Money(minorUnits: 850, currencyCode: "USD"), category: .eatingOut, cardID: store.cards[0].id)
            payment.attachmentFilename = newlyCommitted
            #expect(store.save(payment))
        }

        #expect(removed == 0)
        #expect(AttachmentStore.loadData(filename: newlyCommitted, in: folder) != nil)
    }

    @Test func cancelledOrSupersededPruneAbortsBeforeDeletion() async throws {
        let folder = try makeTempFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = makeStore()
        let imageData = makeJPEGData()

        let file = try AttachmentStore.saveImageData(imageData, in: folder, protectInFlight: false)

        // Simulate backup restore or newer prune cancelling this run before deletion
        let removed = await store.runAttachmentOrphanPrune(in: folder) {
            store.cancelPendingAttachmentOrphanPrune()
        }

        #expect(removed == 0)
        #expect(AttachmentStore.loadData(filename: file, in: folder) != nil)
    }

    @Test func undoProtectsDeletedAttachmentAndCancellationReleasesInFlightLease() async throws {
        let folder = try makeTempFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = makeStore()
        let imageData = makeJPEGData()

        // 1. Committed payment deleted into Undo window stays protected until clearUndo()
        let filename = try AttachmentStore.saveImageData(imageData, in: folder, protectInFlight: false)
        var payment = Payment(amount: Money(minorUnits: 500, currencyCode: "USD"), category: .groceries, cardID: store.cards[0].id)
        payment.attachmentFilename = filename
        #expect(store.save(payment))
        store.delete(payment)

        #expect(await store.runAttachmentOrphanPrune(in: folder) == 0)
        #expect(AttachmentStore.loadData(filename: filename, in: folder) != nil)

        store.clearUndo()
        #expect(await store.runAttachmentOrphanPrune(in: folder) == 1)
        #expect(AttachmentStore.loadData(filename: filename, in: folder) == nil)

        // 2. Cancelled in-flight save deletes file and releases its lease cleanly
        let cancelled = try await AttachmentStore.saveImageDataAsync(imageData, in: folder, protectInFlight: true)
        #expect(AttachmentStore.isProtectedInFlight(cancelled))
        AttachmentStore.delete(filename: cancelled, in: folder)
        #expect(!AttachmentStore.isProtectedInFlight(cancelled))
        #expect(AttachmentStore.loadData(filename: cancelled, in: folder) == nil)
    }
}
