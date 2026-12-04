@preconcurrency import CloudKit
import Foundation
import Testing
@testable import MoneyApp

/// One test or more per problem found reviewing the atomic transfer and
/// recurring obligation work, and two that guard behaviour that was right.
@MainActor
struct ArchitectureReviewTests {
    let calendar = CurrencyIntegrityTests().calendar

    func gbp(_ pence: Int) -> Money { Money(minorUnits: pence, currencyCode: "GBP") }

    func day(_ offset: Int, in store: MoneyStore) -> Date {
        store.calendar.date(byAdding: .day, value: offset, to: store.startOfToday) ?? store.now
    }

    func makeStore(sharing: SharedPlanService? = nil, bills: [Bill] = []) -> MoneyStore {
        let start = calendar.startOfDay(for: .now)
        let end = calendar.date(byAdding: .day, value: 30, to: start) ?? start
        let snapshot = MoneySnapshot(
            cards: [
                Card(name: "Everyday", currencyCode: "GBP", tint: .violet, openingBalance: 100_000),
                Card(name: "Old", currencyCode: "GBP", tint: .ocean, openingBalance: 100_000),
            ],
            payments: [],
            bills: bills,
            plan: SpendingPlan(limit: gbp(100_000), start: start, end: end),
            checkItems: []
        )
        return MoneyStore(snapshot: snapshot, now: .now, calendar: calendar, sharing: sharing)
    }

    /// Weekly from `first` days away, with every occurrence this cycle made.
    func weekly(from first: Int) -> MoneyStore {
        let due = calendar.date(byAdding: .day, value: first, to: calendar.startOfDay(for: .now)) ?? .now
        return makeStore(bills: [Bill(name: "Class", amount: gbp(5_000), dueDate: due, repeats: .weekly, systemImage: "music.note")])
    }

    func unpaidDays(_ store: MoneyStore) -> [Int] {
        store.bills.filter { !$0.isPaid && $0.dueDate < store.plan.end }
            .map { store.calendar.dateComponents([.day], from: store.startOfToday, to: $0.dueDate).day ?? -99 }
            .sorted()
    }

    // MARK: 1. Foreign bills with no valuation

    @Test func unvaluedForeignBillConservativelyReservesFundsAndMarksEstimate() throws {
        let store = makeStore()
        store.rates = nil
        let before = store.allowance.dailyAmount
        let bill = Bill(name: "Cloud", amount: Money(minorUnits: 1_900, currencyCode: "JPY"), dueDate: day(0, in: store))
        store.bills = [bill]
        #expect(before > 0)
        let reserved = store.allowance
        #expect(reserved.dailyAmount < before)
        #expect(reserved.remainingToday <= 0)
        #expect(reserved.isEstimate)
        #expect(store.pendingBillCount == 1)
        store.bills[0].paidOn = store.now
        let settled = store.allowance
        #expect(settled.dailyAmount == reserved.dailyAmount)
        #expect(settled.remainingToday == reserved.remainingToday)
        #expect(settled.isEstimate)
    }

    @Test func freshCachedRatesStillValueOldBills() async throws {
        let store = makeStore()
        store.bills = [Bill(name: "Cloud", amount: Money(minorUnits: 1_900, currencyCode: "JPY"), dueDate: day(1, in: store))]
        store.rates = RateTable(base: "GBP", rates: ["GBP": 1, "JPY": 190], updatedAt: store.now)
        #expect(await store.refreshRates())
        #expect(store.bills[0].planValuation == gbp(1_000))
        #expect(store.pendingBillCount == 0)
    }

    // MARK: 2. Deleting a card

    @Test func deletingACardLeavesItsBillsPaid() throws {
        let store = weekly(from: 0)
        let old = try #require(store.cards.last)
        store.defaultCardID = old.id
        let bill = try #require(store.bills.first)
        #expect(store.markPaid(bill))
        store.deleteCard(id: old.id)
        #expect(store.payments.isEmpty)
        #expect(store.bills.first { $0.id == bill.id }?.isPaid == true)
    }

    // MARK: 3 and 4. Editing a schedule

    @Test func editingAPaidBillStartsAtTheNextOne() throws {
        let store = weekly(from: 0)
        let paid = try #require(store.bills.first)
        #expect(store.markPaid(paid))
        let bill = try #require(store.bills.first { $0.id == paid.id })
        let due = store.nextEditableDue(for: bill)
        #expect(due == day(7, in: store))
        #expect(store.replaceBillSeries(bill, with: Bill(name: "Class", amount: gbp(6_000), dueDate: due, repeats: .weekly)))
        #expect(unpaidDays(store) == [7, 14, 21, 28])
        #expect(store.bills.filter { !$0.isPaid }.allSatisfy { $0.amount == gbp(6_000) && $0.systemImage == "music.note" })
    }

    @Test func editingAnOverdueBillDoesNotChargeTodayToo() throws {
        let store = weekly(from: -2)
        let overdue = try #require(store.bills.first)
        let due = store.nextEditableDue(for: overdue)
        #expect(due == day(5, in: store))
        #expect(store.replaceBillSeries(overdue, with: Bill(name: "Class", amount: gbp(6_000), dueDate: due, repeats: .weekly)))
        #expect(unpaidDays(store) == [-2, 5, 12, 19, 26])
    }

    @Test func editingALaterBillKeepsTheEarlierOnes() throws {
        let store = weekly(from: 7)
        let third = try #require(store.bills.first { $0.dueDate == day(21, in: store) })
        #expect(store.replaceBillSeries(third, with: Bill(name: "Class", amount: gbp(6_000), dueDate: third.dueDate, repeats: .weekly)))
        #expect(unpaidDays(store) == [7, 14, 21, 28])
        #expect(store.bills.first { $0.dueDate == day(14, in: store) }?.amount == gbp(5_000))
        #expect(store.bills.first { $0.dueDate == day(21, in: store) }?.amount == gbp(6_000))
    }

    @Test func aBillPaidEarlyIsNotAskedForAgain() throws {
        let store = weekly(from: 7)
        let second = try #require(store.bills.first { $0.dueDate == day(14, in: store) })
        #expect(store.markPaid(second))
        let first = try #require(store.bills.first { $0.dueDate == day(7, in: store) })
        #expect(store.replaceBillSeries(first, with: Bill(name: "Class", amount: gbp(6_000), dueDate: first.dueDate, repeats: .weekly)))
        #expect(unpaidDays(store) == [7, 21, 28])
        store.persist()
        #expect(unpaidDays(store) == [7, 21, 28])
    }

    // MARK: 5. Editing bill payments

    @Test func aBillPaymentFromAClosedCycleCanBeEdited() throws {
        let store = weekly(from: 3)
        let bill = try #require(store.bills.first)
        let card = try #require(store.cards.first)
        // As the version before occurrences left it: linked, but the bill rolled on.
        let paid = Payment(amount: gbp(5_000), category: .bills, cardID: card.id, date: day(-30, in: store), billID: bill.id)
        store.payments = [paid]
        var edited = paid
        edited.note = "January"
        edited.amount = gbp(5_200)
        #expect(store.save(edited))
        #expect(store.saveProblem == nil)
        #expect(store.payments.first?.amount == gbp(5_200))
        #expect(store.bills.first { $0.id == bill.id }?.isPaid == false)
    }

    @Test func aRefusedEditSaysWhy() throws {
        let store = weekly(from: 0)
        #expect(store.markPaid(try #require(store.bills.first)))
        var edited = try #require(store.payments.first)
        edited.amount = gbp(1)
        #expect(!store.save(edited))
        #expect(store.saveProblem == .settlesBill)
    }

    // MARK: 6. Starting again while sharing

    func participant() -> SharedPlanService {
        SharedPlanService(state: .init(role: .participant, zoneName: "SharedPlan", zoneOwnerName: "owner", planName: "Us", joinedOn: .now))
    }

    @Test func startingFreshWorksWhileSharing() throws {
        let store = makeStore(sharing: participant())
        #expect(throws: SharedPlanService.SharingError.self) { try store.deleteAll() }
        #expect(store.sharing.isActive)
        try store.startFresh()
        #expect(!store.sharing.isActive)
        #expect(store.cards.isEmpty)
    }

    @Test func aFailedResetKeepsTheShare() throws {
        let service = participant()
        let snapshot = makeStore().snapshot
        let writer = SnapshotWriter(save: { _ in }, remove: { throw CocoaError(.fileWriteNoPermission) })
        let store = MoneyStore(snapshot: snapshot, now: .now, calendar: calendar, writer: writer, sharing: service)
        #expect(throws: CocoaError.self) { try store.startFresh() }
        #expect(service.isActive)
        #expect(!store.cards.isEmpty)
    }

    // MARK: 7. Mark paid on Today

    @Test func markPaidIsOfferedExactlyWhenItWorks() throws {
        let store = weekly(from: 7)
        for bill in store.bills {
            let offered = store.canMarkPaid(bill)
            #expect(offered == (bill.dueDate < store.plan.end))
            #expect(store.markPaid(bill) == offered)
        }
        let next = try #require(store.upcomingBills.first)
        #expect(!store.canMarkPaid(next))
    }

    // MARK: 8. Shared sync

    @Test func oneRecordInAnotherCurrencyDoesNotBlockTheRest() throws {
        let store = makeStore()
        var good = Payment(amount: gbp(500), category: .groceries, cardID: SharedPlanService.remoteCardID, date: store.now)
        good.addedBy = "Sam"
        var foreign = Payment(amount: Money(minorUnits: 900, currencyCode: "USD"), category: .groceries, cardID: SharedPlanService.remoteCardID, date: store.now)
        foreign.addedBy = "Sam"
        let plan = store.plan
        store.applyShared(.init(upserts: [foreign, good], plan: SpendingPlan(limit: Money(minorUnits: 1, currencyCode: "USD"), start: plan.start, end: plan.end)))
        #expect(store.payments.map(\.id) == [good.id])
        #expect(store.plan == plan)
        #expect(store.notice == .sharedCurrencyMismatch(shared: "USD", mine: "GBP"))
    }

    @Test func aSharedRecordNeverReplacesYourOwn() throws {
        let store = makeStore()
        let mine = Payment(amount: gbp(500), category: .groceries, cardID: try #require(store.cards.first).id, date: store.now)
        #expect(store.save(mine))
        var theirs = mine
        theirs.addedBy = "Sam"
        theirs.note = "Not yours"
        store.applyShared(.init(upserts: [theirs]))
        #expect(store.payments.first?.note == "")
        #expect(store.payments.count == 1)
    }

    @Test func anUnreadableRecordIsSkipped() throws {
        let zone = CKRecordZone.ID(zoneName: "SharedPlan", ownerName: "owner")
        let payment = Payment(amount: gbp(500), category: .groceries, cardID: UUID(), date: .now)
        let good = CloudRecords.record(for: payment, addedBy: "Sam", zoneID: zone)
        let zero = CloudRecords.record(for: Payment(amount: gbp(0), category: .groceries, cardID: UUID(), date: .now), addedBy: "Sam", zoneID: zone)
        var changes = SharedPlanService.Changes()
        SharedPlanService.add(zero, isMine: false, role: .participant, to: &changes)
        SharedPlanService.add(good, isMine: false, role: .participant, to: &changes)
        #expect(changes.upserts.map(\.id) == [payment.id])
    }

    // MARK: 9. Writes

    @Test func aFailedWriteDoesNotHideAnOlderOne() throws {
        final class Disk: @unchecked Sendable { var isFull = true; var writes = 0 }
        let disk = Disk()
        let writer = SnapshotWriter(save: { _ in
            if disk.isFull { throw CocoaError(.fileWriteOutOfSpace) }
            disk.writes += 1
        }, remove: {})
        let snapshot = makeStore().snapshot
        #expect(throws: CocoaError.self) { try writer.write(snapshot, sequence: 2) }
        disk.isFull = false
        try writer.write(snapshot, sequence: 1)
        #expect(disk.writes == 1)
    }

    @Test func committingInTheBackgroundLeavesTheMainThread() async throws {
        final class Seen: @unchecked Sendable { var onMain: Bool? }
        let seen = Seen()
        let writer = SnapshotWriter(save: { _ in seen.onMain = Thread.isMainThread }, remove: {})
        let store = MoneyStore(snapshot: makeStore().snapshot, now: .now, calendar: calendar, writer: writer)
        try await store.commitInBackground()
        #expect(seen.onMain == false)
    }
}
