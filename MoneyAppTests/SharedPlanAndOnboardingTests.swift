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
    }
}

@MainActor
struct OnboardingModelTests {
    @Test("Card step cannot advance while balance is empty")
    func enforcesCanContinue() {
        let model = OnboardingModel(now: Date(timeIntervalSince1970: 1_800_000_000), currencyCode: "GBP")
        model.next() // welcome -> card
        #expect(model.step == .card)
        #expect(model.canContinue == false)
        // Even without debounce wait, empty balance blocks advancing.
        model.next()
        #expect(model.step == .card)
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
