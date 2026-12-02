import CloudKit
import Foundation
import Testing
@testable import MoneyApp

@MainActor
struct SharedPlanTests {
    let zoneID = CKRecordZone.ID(zoneName: "SharedPlan", ownerName: CKCurrentUserDefaultName)

    @Test("CloudRecords rejects negative amounts and inverted plan dates")
    func rejectsCorruptedRemoteRecords() {
        let badPayment = CKRecord(recordType: CloudRecords.paymentType, recordID: CKRecord.ID(recordName: UUID().uuidString, zoneID: zoneID))
        badPayment["kind"] = Payment.Kind.moneyOut.rawValue
        badPayment["amount"] = -500
        badPayment["currency"] = "GBP"
        badPayment["date"] = Date.now
        #expect(CloudRecords.payment(from: badPayment, remoteCardID: SharedPlanService.remoteCardID) == nil)

        let badPlan = CKRecord(recordType: CloudRecords.planType, recordID: CKRecord.ID(recordName: CloudRecords.planRecordName, zoneID: zoneID))
        badPlan["limit"] = 10_000
        badPlan["currency"] = "GBP"
        badPlan["start"] = Date(timeIntervalSince1970: 2_000)
        badPlan["end"] = Date(timeIntervalSince1970: 1_000)
        #expect(CloudRecords.plan(from: badPlan) == nil)
    }

    @Test("Sync coalesces overlapping triggers into a single follow-up pass")
    func syncCoalescing() {
        let service = SharedPlanService()
        #expect(service.beginSync() == true)
        #expect(service.beginSync() == false)
        #expect(service.endSync(error: nil) == true)
        #expect(service.beginSync() == true)
        #expect(service.endSync(error: nil) == false)
    }

    @Test("Applying a smaller shared plan clamps setAside and posts currency mismatch")
    func applySharedClampsAndChecksCurrency() {
        let store = MoneyStore.sample()
        store.setAside(store.maxSetAside)
        #expect(store.plan.setAside != nil)

        var shrink = SharedPlanService.Changes()
        shrink.plan = SpendingPlan(limit: Money(minorUnits: 100, currencyCode: store.currencyCode), start: store.plan.start, end: store.plan.end)
        store.applyShared(shrink)
        #expect((store.plan.setAside ?? 0) <= store.maxSetAside)
        #expect(store.plan.cycleOpeningCash == nil)

        var mismatch = SharedPlanService.Changes()
        mismatch.plan = SpendingPlan(limit: Money(minorUnits: 50_000, currencyCode: "JPY"), start: store.plan.start, end: store.plan.end)
        store.applyShared(mismatch)
        #expect(store.notice != nil)
    }
}

/// What batches 1 to 3 gained while being combined with the architecture work.
@MainActor
struct CombinedBatchesTests {
    @Test("Uploads stay under CloudKit's limit and send each record once", arguments: [(0, 0), (1, 0), (0, 1), (200, 1), (199, 2), (450, 320), (0, 401)])
    func uploadBatches(saves: Int, deletes: Int) {
        let batches = SharedPlanService.uploadBatches(saves: saves, deletes: deletes)
        #expect(batches.allSatisfy { !($0.saves.isEmpty && $0.deletes.isEmpty) && $0.saves.count + $0.deletes.count <= 200 })
        #expect(batches.flatMap { Array($0.saves) } == Array(0..<saves))
        #expect(batches.flatMap { Array($0.deletes) } == Array(0..<deletes))
    }

    @Test("Starting over removes shared payments deleted meanwhile, and only those")
    func fullDownloadReconciles() throws {
        let store = MoneyStore.sample()
        let card = try #require(store.cards.first)
        let mine = Payment(amount: Money(minorUnits: 100, currencyCode: store.currencyCode), category: .groceries, cardID: card.id)
        var kept = Payment(amount: Money(minorUnits: 200, currencyCode: store.currencyCode), category: .groceries, cardID: SharedPlanService.remoteCardID)
        kept.addedBy = "Sam"
        var gone = Payment(amount: kept.amount, category: .groceries, cardID: SharedPlanService.remoteCardID)
        gone.addedBy = "Sam"
        store.payments = [mine, kept, gone]
        store.applyShared(.init(upserts: [kept]))
        #expect(store.payments.count == 3, "A normal sync removed something")
        store.applyShared(.init(upserts: [kept], isEverything: true))
        #expect(Set(store.payments.map(\.id)) == [mine.id, kept.id])
        store.applyShared(.init(isEverything: true))
        #expect(store.payments.map(\.id) == [mine.id])
    }

    @Test("Two stores on one writer never skip each other's newer write")
    func sequencesAreShared() async throws {
        final class Disk: @unchecked Sendable { var writes = 0 }
        let disk = Disk()
        let writer = SnapshotWriter(save: { _ in disk.writes += 1 }, remove: {})
        let first = MoneyStore(snapshot: MoneyStore.sample().snapshot, writer: writer)
        for _ in 0..<3 { try await first.commitInBackground() }
        let second = MoneyStore(snapshot: MoneyStore.sample().snapshot, writer: writer)
        try await second.commitInBackground()
        #expect(disk.writes == 4)
    }

    @Test("A change still to be synced survives a later one that isn't")
    func localChangeKeepsItsSync() {
        let writer = SnapshotWriter(save: { _ in }, remove: {})
        let store = MoneyStore(snapshot: MoneyStore.sample().snapshot, writer: writer)
        store.persist(syncShared: false)
        #expect(!store.hasUnsyncedWrite)
        store.persist()
        store.persist(syncShared: false)
        #expect(store.hasUnsyncedWrite)
    }

    @Test("Changes from the shared plan don't ask to be synced back")
    func sharedChangesDoNotScheduleSync() throws {
        let writer = SnapshotWriter(save: { _ in }, remove: {})
        let store = MoneyStore(snapshot: MoneyStore.sample().snapshot, writer: writer)
        var theirs = Payment(amount: Money(minorUnits: 200, currencyCode: store.currencyCode), category: .groceries, cardID: SharedPlanService.remoteCardID)
        theirs.addedBy = "Sam"
        store.applyShared(.init(upserts: [theirs]))
        #expect(store.sharedPaymentCount == 1)
        #expect(!store.hasUnsyncedWrite)
        store.persist(syncShared: false)
        #expect(!store.hasUnsyncedWrite)
    }

    @Test("A sync pass answers the changes made before it, so it isn't run again for them")
    func uploadClearsTheSyncFlag() async {
        let writer = SnapshotWriter(save: { _ in }, remove: {})
        let store = MoneyStore(snapshot: MoneyStore.sample().snapshot, writer: writer)
        // Not sharing, so the pass never reaches CloudKit.
        #expect(!store.sharing.isActive)
        store.persist()
        #expect(store.hasUnsyncedWrite)
        let runsAgain = await store.syncOnce()
        #expect(!store.hasUnsyncedWrite)
        #expect(!runsAgain)
    }

    @Test("Starting over clears the notice about the old data")
    func resetClearsNotices() throws {
        let store = MoneyStore.sample()
        store.post(.ratesFailed)
        try store.deleteAll()
        #expect(store.notice == nil)
    }
}

struct CSVHardeningTests {
    @Test("Summary/footer rows are skipped instead of aborting the whole CSV")
    func skipsFooterRows() throws {
        let csv = """
        Date,Description,Amount
        2026-11-01,Coffee,-4.50
        2026-11-02,Lunch,-12.00
        Total,,-16.50
        """
        let result = try CSVImporter.parse(csv, fractionDigits: 2)
        #expect(result.rows.count == 2)
        #expect(result.skippedLines == 1)
    }

    @Test("Currency-prefixed negatives, trailing minus, and 3-decimal thousands parse cleanly")
    func amountEdgeCases() {
        #expect(CSVImporter.parseAmount("£-12.50", fractionDigits: 2) == -1_250)
        #expect(CSVImporter.parseAmount("12.50-", fractionDigits: 2) == -1_250)
        #expect(CSVImporter.parseAmount("1,000,000", fractionDigits: 3) == 1_000_000_000)
        #expect(CSVImporter.parseAmount("12.50 ref A-1", fractionDigits: 2) == 1_250)
        #expect(CSVImporter.parseAmount("12.5 ref A-1", fractionDigits: 2) == 1_250)
        #expect(CSVImporter.parseAmount("12 ref 99", fractionDigits: 2) == 1_200)
        #expect(CSVImporter.parseAmount("12.50 ref A-", fractionDigits: 2) == 1_250)
        #expect(CSVImporter.parseAmount("1.500", fractionDigits: 2) == 150_000)
        #expect(CSVImporter.parseAmount("1.234", fractionDigits: 3) == 1_234)
        #expect(CSVImporter.parseAmount("1 234,56", fractionDigits: 2) == 123_456)
        #expect(CSVImporter.parseAmount("1\u{00A0}234,56", fractionDigits: 2) == 123_456)
        #expect(CSVImporter.parseAmount("1\u{202F}234,56", fractionDigits: 2) == 123_456)
        #expect(CSVImporter.parseAmount("1,234.56", fractionDigits: 2) == 123_456)
        #expect(CSVImporter.parseAmount("(7.00)", fractionDigits: 2) == -700)
    }
}

@MainActor
struct OnboardingModelTests {
    @Test("Card step cannot advance while balance is empty")
    func enforcesCanContinue() async throws {
        let model = OnboardingModel(now: Date(timeIntervalSince1970: 1_800_000_000), currencyCode: "GBP")
        model.next() // welcome -> card
        #expect(model.step == .card)
        #expect(model.canContinue == false)
        // Past the double-tap delay, so only the empty balance can block it.
        try await Task.sleep(for: .milliseconds(400))
        model.next()
        #expect(model.step == .card)
        // And once there is one, nothing does.
        model.balance = AmountInput(money: Money(minorUnits: 100_000, currencyCode: "GBP"))
        model.next()
        #expect(model.step == .payday)
    }

    @Test("Logging an example payment uses injected clock and leaves no Undo banner")
    func examplePaymentIsDeterministic() throws {
        let fixedNow = Date(timeIntervalSince1970: 1_800_000_000)
        let model = OnboardingModel(now: fixedNow, currencyCode: "GBP")
        model.balance = AmountInput(money: Money(minorUnits: 100_000, currencyCode: "GBP"))
        let store = MoneyStore.sample(now: fixedNow)
        model.commit(to: store)
        let example = try #require(model.examples.first)
        model.logExample(example, in: store)
        #expect(store.payments.count == 1)
        #expect(store.payments.first?.date == fixedNow)
        #expect(store.lastChange == nil)
    }
}
