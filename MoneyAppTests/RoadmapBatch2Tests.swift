import Foundation
import Testing
import UIKit
@testable import MoneyApp

@MainActor
struct RoadmapBatch2Tests {
    private var now: Date { Date(timeIntervalSince1970: 1_800_000_000) }
    private func gbp(_ units: Int) -> Money { Money(minorUnits: units, currencyCode: "GBP") }

    // MARK: E & F. Widgets & Interactive Quick-Add

    @Test func widgetSnapshotIncludesGoalsSubscriptionsAndQuickAddPresets() throws {
        let daily = Card(name: "Daily", currencyCode: "GBP", tint: .violet, openingBalance: 100_000)
        let savings = Card(name: "Holiday", currencyCode: "GBP", tint: .mint, openingBalance: 25_000, isSpendable: false)
        let plan = SpendingPlan(limit: gbp(100_000), start: now, end: now.addingTimeInterval(14 * 86_400), cycleOpeningCash: 100_000)
        let goal = SavingsGoal(cardID: savings.id, name: "Holiday", target: gbp(50_000))
        let sub = Bill(name: "Music", amount: gbp(1_099), dueDate: now.addingTimeInterval(3 * 86_400), repeats: .monthly, isSubscription: true)
        let fav = FavoritePayment(note: "Coffee", amount: gbp(450), category: .eatingOut)
        let store = MoneyStore(
            snapshot: MoneySnapshot(
                cards: [daily, savings],
                payments: [],
                bills: [sub],
                plan: plan,
                checkItems: [],
                savingsGoals: [goal],
                favoritePayments: [fav]
            ),
            now: now
        )

        let snap = store.widgetSnapshot
        #expect(snap.goals?.count == 1)
        #expect(snap.goals?.first?.savedMinorUnits == 25_000)
        #expect(snap.goals?.first?.progress == 0.5)
        #expect(snap.upcomingSubscriptions?.count == 1)
        #expect(snap.upcomingSubscriptions?.first?.name == "Music")
        #expect(snap.quickAddPresets?.count == 1)
        #expect(snap.quickAddPresets?.first?.title == "Coffee")

        // Round-trip backward-compatible WidgetSnapshot encoding
        let encoded = try JSONEncoder().encode(snap)
        let decoded = try JSONDecoder().decode(WidgetSnapshot.self, from: encoded)
        #expect(decoded == snap)
    }

    @Test func quickAddWidgetQueueDeduplicatesAndDrainsThroughStoreValidation() throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let queueDir = folder.appending(path: "QuickAddQueue", directoryHint: .isDirectory)

        let fav = FavoritePayment(note: "Coffee", amount: gbp(450), category: .eatingOut)
        let first = PendingWidgetQuickAdd(id: UUID(), presetID: fav.id, title: "Coffee", amountMinorUnits: 450, currencyCode: "GBP", categoryRaw: SpendCategory.eatingOut.rawValue, requestedAt: now)
        let dup = PendingWidgetQuickAdd(id: UUID(), presetID: fav.id, title: "Coffee", amountMinorUnits: 450, currencyCode: "GBP", categoryRaw: SpendCategory.eatingOut.rawValue, requestedAt: now.addingTimeInterval(2))
        #expect(PendingWidgetQuickAdd.enqueue(first, in: queueDir))
        #expect(!PendingWidgetQuickAdd.enqueue(dup, in: queueDir))
        #expect(PendingWidgetQuickAdd.loadQueue(in: queueDir).count == 1)

        let daily = Card(name: "Daily", currencyCode: "GBP", tint: .violet, openingBalance: 50_000)
        let plan = SpendingPlan(limit: gbp(50_000), start: now, end: now.addingTimeInterval(14 * 86_400), cycleOpeningCash: 50_000)
        let store = MoneyStore(snapshot: MoneySnapshot(cards: [daily], payments: [], bills: [], plan: plan, checkItems: [], favoritePayments: [fav]), now: now)

        // B05: Enforces biometric lock on drain (retains entry while locked).
        #expect(store.drainPendingWidgetQuickAdds(in: queueDir, isBiometricLocked: true) == 0)
        #expect(PendingWidgetQuickAdd.loadQueue(in: queueDir).count == 1)

        // Drains cleanly when unlocked and uses item.id as Payment.id for crash-safe idempotency.
        let drained = store.drainPendingWidgetQuickAdds(in: queueDir, isBiometricLocked: false)
        #expect(drained == 1)
        #expect(store.payments.count == 1)
        #expect(store.payments[0].id == first.id)
        #expect(store.payments[0].note == "Coffee")
        #expect(store.payments[0].amount == gbp(450))
        #expect(PendingWidgetQuickAdd.loadQueue(in: queueDir).isEmpty)

        // Replaying the same idempotency ID does not duplicate the payment.
        #expect(PendingWidgetQuickAdd.enqueue(first, in: queueDir))
        #expect(store.drainPendingWidgetQuickAdds(in: queueDir, isBiometricLocked: false) == 0)
        #expect(store.payments.count == 1)
        #expect(PendingWidgetQuickAdd.loadQueue(in: queueDir).isEmpty)

        // B05 durable acknowledgement: a failing disk write rolls back and keeps the queue file intact;
        // retrying with a succeeding writer commits once and removes the queue file.
        let second = PendingWidgetQuickAdd(id: UUID(), presetID: fav.id, title: "Coffee", amountMinorUnits: 450, currencyCode: "GBP", categoryRaw: SpendCategory.eatingOut.rawValue, requestedAt: now.addingTimeInterval(60))
        #expect(PendingWidgetQuickAdd.enqueue(second, in: queueDir))
        let failingStore = MoneyStore(
            snapshot: MoneySnapshot(cards: [daily], payments: [], bills: [], plan: plan, checkItems: [], favoritePayments: [fav]),
            now: now,
            writer: SnapshotWriter(save: { _ in throw CocoaError(.fileWriteNoPermission) }, remove: {})
        )
        #expect(failingStore.drainPendingWidgetQuickAdds(in: queueDir, isBiometricLocked: false) == 0)
        #expect(failingStore.payments.isEmpty)
        #expect(PendingWidgetQuickAdd.loadQueue(in: queueDir).map(\.id) == [second.id])

        // Retry with a succeeding durable writer commits once and acknowledges (removes) the queue file.
        let succeedingStore = MoneyStore(
            snapshot: MoneySnapshot(cards: [daily], payments: [], bills: [], plan: plan, checkItems: [], favoritePayments: [fav]),
            now: now,
            writer: SnapshotWriter(save: { _ in }, remove: {})
        )
        #expect(succeedingStore.drainPendingWidgetQuickAdds(in: queueDir, isBiometricLocked: false) == 1)
        #expect(succeedingStore.payments.map(\.id) == [second.id])
        #expect(PendingWidgetQuickAdd.loadQueue(in: queueDir).isEmpty)

        // Re-enqueuing the same idempotency ID does not duplicate the expense on retry.
        #expect(PendingWidgetQuickAdd.enqueue(second, in: queueDir))
        #expect(succeedingStore.drainPendingWidgetQuickAdds(in: queueDir, isBiometricLocked: false) == 0)
        #expect(succeedingStore.payments.count == 1)
        #expect(PendingWidgetQuickAdd.loadQueue(in: queueDir).isEmpty)
    }

    @Test func staleWidgetRequestsRemainQueuedWithoutRecordingDifferentExpense() throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let queue = folder.appending(path: "QuickAddQueue", directoryHint: .isDirectory)
        let original = FavoritePayment(note: "Coffee", amount: gbp(450), category: .eatingOut)
        let edited = FavoritePayment(id: original.id, note: "Coffee", amount: gbp(900), category: .eatingOut)
        let request = PendingWidgetQuickAdd(id: UUID(), presetID: original.id, title: original.note, amountMinorUnits: 450, currencyCode: "GBP", categoryRaw: original.category.rawValue, requestedAt: now)
        let deleted = PendingWidgetQuickAdd(id: UUID(), presetID: UUID(), title: "Deleted", amountMinorUnits: 100, currencyCode: "GBP", categoryRaw: original.category.rawValue, requestedAt: now)
        #expect(PendingWidgetQuickAdd.enqueue(request, in: queue))
        #expect(PendingWidgetQuickAdd.enqueue(deleted, in: queue))
        let daily = Card(name: "Main", currencyCode: "GBP", tint: .violet, openingBalance: 50_000)
        let plan = SpendingPlan(limit: gbp(50_000), start: now, end: now.addingTimeInterval(14 * 86_400), cycleOpeningCash: 50_000)
        let store = MoneyStore(snapshot: MoneySnapshot(cards: [daily], payments: [], bills: [], plan: plan, checkItems: [], favoritePayments: [edited]), now: now)
        #expect(store.drainPendingWidgetQuickAdds(in: queue, isBiometricLocked: false) == 0)
        #expect(store.payments.isEmpty)
        #expect(Set(PendingWidgetQuickAdd.loadQueue(in: queue).map(\.id)) == Set([request.id, deleted.id]))
    }

    @Test func crashSafeEraseRemovesAncillaryStores() throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }

        let snapshot = MoneySnapshot.empty(currencyCode: "GBP", now: now, calendar: .current)
        try snapshot.save(in: folder)
        let attachDir = folder.appending(path: "Attachments", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: attachDir, withIntermediateDirectories: true)
        try Data("img".utf8).write(to: attachDir.appending(path: "receipt.jpg"))
        try Data("{}".utf8).write(to: folder.appending(path: "personal-sync-state.json"))

        try MoneySnapshot.deleteSaved(in: folder)
        #expect(!FileManager.default.fileExists(atPath: attachDir.path(percentEncoded: false)))
        #expect(!FileManager.default.fileExists(atPath: folder.appending(path: "personal-sync-state.json").path(percentEncoded: false)))
        #expect(!FileManager.default.fileExists(atPath: folder.appending(path: "money.json").path(percentEncoded: false)))
    }

    @Test func bulkEditRollsBackFullPlanAndReportsSkippedRecords() {
        let gbp1 = Card(name: "GBP 1", currencyCode: "GBP", tint: .violet, openingBalance: 100_000)
        let gbp2 = Card(name: "GBP 2", currencyCode: "GBP", tint: .ink, openingBalance: 50_000, isSpendable: false)
        let p1 = Payment(amount: gbp(5_000), category: .eatingOut, cardID: gbp1.id, note: "Lunch", date: now)
        let move = Payment(kind: .move, amount: gbp(1_000), category: .other, cardID: gbp1.id, date: now, destinationCardID: gbp2.id, destinationAmount: gbp(1_000))
        var plan = SpendingPlan(limit: gbp(100_000), start: now, end: now.addingTimeInterval(14 * 86_400), cycleOpeningCash: 100_000)
        plan.setAside = 10_000
        let failing = MoneyStore(
            snapshot: MoneySnapshot(cards: [gbp1, gbp2], payments: [p1, move], bills: [], plan: plan, checkItems: []),
            now: now,
            writer: SnapshotWriter(save: { _ in throw CocoaError(.fileWriteNoPermission) }, remove: {})
        )
        let outcome = failing.bulkReassignCardDetailed(paymentIDs: Set([p1.id, move.id]), to: gbp2.id)
        #expect(outcome.failed)
        #expect(outcome.updated == 0)
        #expect(outcome.skipped == 1)
        #expect(failing.payments.first(where: { $0.id == p1.id })?.cardID == gbp1.id)
        #expect(failing.plan == plan)
        #expect(failing.plan.setAside == 10_000)
    }

    // MARK: G. Transaction Attachments

    @Test func attachmentStoreSavesCompressesLoadsDeletesAndPrunes() throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }

        let renderer = UIGraphicsImageRenderer(size: CGSize(width: 64, height: 64))
        let image = renderer.image { ctx in
            UIColor.systemPurple.setFill()
            ctx.fill(CGRect(x: 0, y: 0, width: 64, height: 64))
        }
        let png = try #require(image.pngData())
        let filename = try AttachmentStore.saveImageData(png, in: folder)
        #expect(AttachmentStore.loadData(filename: filename, in: folder) != nil)

        // Path traversal rejected
        #expect(AttachmentStore.loadData(filename: "../secret.jpg", in: folder) == nil)

        // Orphan pruning keeps referenced and removes unreferenced
        let orphan = try AttachmentStore.saveImageData(png, in: folder)
        AttachmentStore.pruneOrphans(keeping: [filename], in: folder)
        #expect(AttachmentStore.loadData(filename: filename, in: folder) != nil)
        #expect(AttachmentStore.loadData(filename: orphan, in: folder) == nil)

        // Delete removes file
        AttachmentStore.delete(filename: filename, in: folder)
        #expect(AttachmentStore.loadData(filename: filename, in: folder) == nil)
    }

    // MARK: H. Bulk Transaction Editing

    @Test func bulkEditRespectsCurrencyTransfersSharedRecordsAndReopensBills() throws {
        let gbp1 = Card(name: "GBP 1", currencyCode: "GBP", tint: .violet, openingBalance: 100_000)
        let gbp2 = Card(name: "GBP 2", currencyCode: "GBP", tint: .ink, openingBalance: 50_000)
        let eurCard = Card(name: "EUR", currencyCode: "EUR", tint: .ocean, openingBalance: 20_000)
        let bill = Bill(name: "Gym", amount: gbp(3_000), dueDate: now, paidOn: now)

        let p1 = Payment(amount: gbp(500), category: .eatingOut, cardID: gbp1.id, note: "Coffee", date: now)
        let p2 = Payment(amount: gbp(3_000), category: .bills, cardID: gbp1.id, note: "Gym", date: now, billID: bill.id)
        let move = Payment(kind: .move, amount: gbp(1_000), category: .other, cardID: gbp1.id, date: now, destinationCardID: gbp2.id, destinationAmount: gbp(1_000))
        var shared = Payment(amount: gbp(800), category: .groceries, cardID: gbp1.id, note: "Partner", date: now)
        shared.addedBy = "Alex"

        let plan = SpendingPlan(limit: gbp(150_000), start: now, end: now.addingTimeInterval(14 * 86_400), cycleOpeningCash: 150_000)
        let store = MoneyStore(
            snapshot: MoneySnapshot(cards: [gbp1, gbp2, eurCard], payments: [p1, p2, move, shared], bills: [bill], plan: plan, checkItems: []),
            now: now
        )
        let allIDs = Set([p1.id, p2.id, move.id, shared.id])

        // Bulk category reassign updates p1 & p2, skips move & shared
        let catCount = store.bulkReassignCategory(paymentIDs: allIDs, to: .groceries)
        #expect(catCount == 2)
        #expect(store.payments.first(where: { $0.id == p1.id })?.category == .groceries)
        #expect(store.payments.first(where: { $0.id == move.id })?.category == .other)

        // Bulk card reassign to EUR card rejects all GBP payments (no cross-currency corruption!)
        #expect(store.bulkReassignCard(paymentIDs: allIDs, to: eurCard.id) == 0)

        // Bulk card reassign to GBP 2 moves p1 & p2, skips move & shared
        let cardCount = store.bulkReassignCard(paymentIDs: allIDs, to: gbp2.id)
        #expect(cardCount == 2)
        #expect(store.payments.first(where: { $0.id == p1.id })?.cardID == gbp2.id)

        // Bulk delete deletes p1, p2, move; skips shared; reopens paid bill
        let delCount = store.bulkDeletePayments(paymentIDs: allIDs)
        #expect(delCount == 3)
        #expect(store.payments.map(\.id) == [shared.id])
        #expect(store.bills.first(where: { $0.id == bill.id })?.isPaid == false)
    }
}
