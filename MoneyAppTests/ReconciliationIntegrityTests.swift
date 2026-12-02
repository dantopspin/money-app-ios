import CloudKit
import Foundation
import Testing
import UserNotifications
@testable import MoneyApp

// MARK: Shared plan: ending it

@MainActor
@Suite(.serialized)
struct SharedPlanStopTests {
    func ownerService() -> SharedPlanService {
        SharedPlanService(state: .init(role: .owner, zoneName: "SharedPlan", zoneOwnerName: "me", planName: "Us", joinedOn: .now))
    }

    let zone = CKRecordZone.ID(zoneName: "SharedPlan", ownerName: "me")

    @Test("Only the item's own result counts: done, already gone, failed, or missing")
    func perItemResults() throws {
        try SharedPlanService.confirmDeleted(zone, in: [zone: .success(())])
        try SharedPlanService.confirmDeleted(zone, in: [zone: .failure(CKError(.zoneNotFound))])
        try SharedPlanService.confirmDeleted(zone, in: [zone: .failure(CKError(.unknownItem))])
        #expect(throws: CKError.self) {
            try SharedPlanService.confirmDeleted(self.zone, in: [self.zone: .failure(CKError(.permissionFailure))])
        }
        // The request returned, but said nothing about this zone.
        let other = CKRecordZone.ID(zoneName: "Other", ownerName: "me")
        #expect(throws: SharedPlanService.SharingError.self) {
            try SharedPlanService.confirmDeleted(self.zone, in: [other: .success(())])
        }
    }

    @Test("A failed stop keeps the plan on this phone", arguments: [CKError.Code.networkFailure, .permissionFailure, .serverRejectedRequest])
    func failureKeepsState(code: CKError.Code) async {
        let service = ownerService()
        defer { service.forget() }
        await #expect(throws: CKError.self) {
            try await service.stop { _, zoneID, _ in
                // The batch call "succeeded"; the zone inside it didn't.
                try SharedPlanService.confirmDeleted(zoneID, in: [zoneID: .failure(CKError(code))])
            }
        }
        #expect(service.isActive)
    }

    @Test("A stop iCloud never answered for keeps the plan")
    func missingResultKeepsState() async {
        let service = ownerService()
        defer { service.forget() }
        await #expect(throws: SharedPlanService.SharingError.self) {
            try await service.stop { _, zoneID, _ in
                try SharedPlanService.confirmDeleted(zoneID, in: [:])
            }
        }
        #expect(service.isActive)
    }

    @Test("A confirmed stop ends the plan here, for owner and participant", arguments: [SharedPlanService.State.Role.owner, .participant])
    func successClears(role: SharedPlanService.State.Role) async throws {
        let service = SharedPlanService(state: .init(role: role, zoneName: "SharedPlan", zoneOwnerName: "me", planName: "Us", joinedOn: .now))
        var asked: SharedPlanService.State.Role?
        try await service.stop { role, zoneID, shareID in
            asked = role
            #expect(shareID.zoneID == zoneID)
        }
        #expect(asked == role)
        #expect(!service.isActive)
    }

    @Test("A stop that finishes after a new plan began leaves the new plan alone")
    func staleCompletion() async throws {
        let service = ownerService()
        defer { service.forget() }
        let joined = SharedPlanService.State(role: .participant, zoneName: "Theirs", zoneOwnerName: "sam", planName: "Sam's", joinedOn: .now)
        let ended = try await service.stop { _, _, _ in
            // While the request was out, this phone joined someone else's plan.
            service.begin(joined, share: nil)
        }
        #expect(!ended)
        #expect(service.state == joined)
    }

    /// The store's "Stop sharing" with a plan holding two of Sam's payments and one of mine.
    func storeWithShare() -> (MoneyStore, SharedPlanService) {
        let service = ownerService()
        let snapshot = MoneyStore.sampleSnapshot(now: .now, calendar: .current)
        let store = MoneyStore(snapshot: snapshot, sharing: service)
        for note in ["Sam 1", "Sam 2"] {
            var payment = Payment(amount: Money(minorUnits: 500, currencyCode: store.currencyCode), category: .groceries, cardID: SharedPlanService.remoteCardID, note: note, date: .now)
            payment.addedBy = "Sam"
            store.payments.append(payment)
        }
        return (store, service)
    }

    @Test("Stop sharing removes other people's payments only once the plan really ended")
    func callerRemovesOnSuccess() async {
        let (store, service) = storeWithShare()
        await store.stopSharing { try await service.stop { _, _, _ in } }
        #expect(!service.isActive)
        #expect(store.sharedPaymentCount == 0)
    }

    @Test("A failed stop keeps other people's payments and says why")
    func callerKeepsOnFailure() async {
        let (store, service) = storeWithShare()
        defer { service.forget() }
        await store.stopSharing {
            try await service.stop { _, zoneID, _ in
                try SharedPlanService.confirmDeleted(zoneID, in: [zoneID: .failure(CKError(.networkFailure))])
            }
        }
        #expect(service.isActive)
        #expect(store.sharedPaymentCount == 2)
        #expect(service.lastError != nil)
    }

    @Test("A late stop leaves the new plan's payments alone")
    func callerKeepsOnStale() async {
        let (store, service) = storeWithShare()
        defer { service.forget() }
        let joined = SharedPlanService.State(role: .participant, zoneName: "Theirs", zoneOwnerName: "sam", planName: "Sam's", joinedOn: .now)
        await store.stopSharing {
            try await service.stop { _, _, _ in service.begin(joined, share: nil) }
        }
        #expect(service.state == joined)
        #expect(store.sharedPaymentCount == 2)
        #expect(service.lastError == nil)
    }
}

// MARK: Delete all data: reminders

/// Stands in for the notification center, and can hold one `add` mid-flight.
@MainActor
final class FakeReminderCenter: ReminderCenter {
    var pending: [String] = []
    var delivered: [String] = []
    var holdNextAdd = false
    private var held: CheckedContinuation<Void, Never>?
    var isHolding: Bool { held != nil }

    func isAllowed() async -> Bool { true }
    func pendingIdentifiers() async -> [String] { pending }
    func deliveredIdentifiers() async -> [String] { delivered }
    func removePending(_ identifiers: [String]) { pending.removeAll { identifiers.contains($0) } }
    func removeDelivered(_ identifiers: [String]) { delivered.removeAll { identifiers.contains($0) } }

    func add(_ request: UNNotificationRequest) async throws {
        if holdNextAdd {
            holdNextAdd = false
            await withCheckedContinuation { held = $0 }
        }
        pending.removeAll { $0 == request.identifier }
        pending.append(request.identifier)
    }

    func release() {
        held?.resume()
        held = nil
    }

    var financialPending: [String] { pending.filter(Reminders.isFinancial) }
}

@MainActor
@Suite(.serialized)
struct DeleteAllRemindersTests {
    let now = Date(timeIntervalSince1970: 1_800_000_000)

    /// A store with a plan, a card and a bill due in a few days.
    func plannedStore() -> MoneyStore {
        let store = MoneyStore.sample(now: now)
        store.bills.append(Bill(name: "Rent", amount: Money(minorUnits: 55_000, currencyCode: store.currencyCode), dueDate: now.addingTimeInterval(3 * 86_400)))
        return store
    }

    func withFakeCenter(_ body: (FakeReminderCenter) async throws -> Void) async rethrows {
        let real = Reminders.notifications
        let fake = FakeReminderCenter()
        Reminders.notifications = fake
        defer { Reminders.notifications = real }
        try await body(fake)
    }

    @Test("Nothing is scheduled while there's no plan, as in onboarding after a delete")
    func noPlanNoReminders() async {
        let store = MoneyStore.sample(now: now)
        try? store.deleteAll(leavingShare: true)
        #expect(store.cards.isEmpty)
        #expect(!Reminders.hasPlan(store))
        await withFakeCenter { center in
            center.pending = ["morning", "bill.\(UUID().uuidString)", "trial"]
            await Reminders.reschedule(for: store)
            #expect(center.pending == ["trial"])
        }
    }

    @Test("Deleting clears pending and delivered money reminders; the trial one stays")
    func deleteClearsReminders() async {
        let store = plannedStore()
        await withFakeCenter { center in
            await Reminders.reschedule(for: store)
            #expect(center.financialPending.contains("morning"))
            #expect(center.financialPending.contains { $0.hasPrefix("bill.") })
            center.pending.append("trial")
            center.delivered = ["morning", "bill.\(UUID().uuidString)", "trial"]

            try? store.deleteAll(leavingShare: true)
            await Reminders.forgetFinancialReminders(for: store)

            #expect(center.pending == ["trial"])
            #expect(center.delivered == ["trial"])
        }
    }

    @Test("A rebuild that began before the delete can't bring reminders back")
    func staleRebuildLoses() async {
        let store = plannedStore()
        await withFakeCenter { center in
            center.holdNextAdd = true
            let before = Task { await Reminders.reschedule(for: store) }
            for _ in 0..<1_000 where !center.isHolding { await Task.yield() }
            #expect(center.isHolding)

            // Deleted while that rebuild is part-way through adding the old reminders.
            try? store.deleteAll(leavingShare: true)
            await Reminders.forgetFinancialReminders(for: store)
            // And while it finishes, an old morning reminder fires.
            center.delivered.append("morning")
            center.release()
            await before.value

            #expect(center.financialPending.isEmpty)
            #expect(center.delivered.isEmpty)
        }
    }
}

// MARK: Delete all data: files

@MainActor
@Suite(.serialized)
struct CrashSafeDeletionTests {
    func makeDirectory() throws -> URL {
        let url = URL.temporaryDirectory.appending(path: "deletion-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    func exists(_ name: String, in directory: URL) -> Bool {
        FileManager.default.fileExists(atPath: directory.appending(path: name).path(percentEncoded: false))
    }

    /// money.json saved and opened once, so money-backup.json is there too.
    func savedRecords(in directory: URL) throws {
        let snapshot = MoneyStore.sampleSnapshot(now: .now, calendar: .current)
        try snapshot.save(in: directory)
        guard case .loaded = MoneySnapshot.load(from: directory) else { throw CocoaError(.fileReadCorruptFile) }
        #expect(exists("money-backup.json", in: directory))
    }

    func isEmpty(_ outcome: MoneySnapshot.LoadOutcome) -> Bool {
        if case .empty = outcome { true } else { false }
    }

    @Test("A delete that stopped after its marker still deletes everything at the next launch")
    func stoppedBeforeRemoving() throws {
        let directory = try makeDirectory()
        try savedRecords(in: directory)
        try Data().write(to: directory.appending(path: MoneySnapshot.erasingName))

        #expect(isEmpty(MoneySnapshot.load(from: directory)))
        #expect(!exists("money.json", in: directory))
        #expect(!exists("money-backup.json", in: directory))
        #expect(!exists(MoneySnapshot.erasingName, in: directory))
    }

    @Test("A delete that stopped with only the backup gone doesn't load the main file", arguments: ["money.json", "money-backup.json"])
    func stoppedPartWay(leftBehind: String) throws {
        let directory = try makeDirectory()
        try savedRecords(in: directory)
        let other = leftBehind == "money.json" ? "money-backup.json" : "money.json"
        try FileManager.default.removeItem(at: directory.appending(path: other))
        try Data().write(to: directory.appending(path: MoneySnapshot.erasingName))

        #expect(isEmpty(MoneySnapshot.load(from: directory)))
        #expect(!exists(leftBehind, in: directory))
    }

    @Test("A finished delete leaves nothing, no marker either")
    func finished() throws {
        let directory = try makeDirectory()
        try savedRecords(in: directory)
        try Data("{}".utf8).write(to: directory.appending(path: "money-damaged-1.json"))
        try MoneySnapshot.deleteSaved(in: directory)

        #expect(try FileManager.default.contentsOfDirectory(atPath: directory.path(percentEncoded: false)).isEmpty)
        #expect(isEmpty(MoneySnapshot.load(from: directory)))
    }

    @Test("A save after a delete that failed part-way keeps those records")
    func saveClearsMarker() throws {
        let directory = try makeDirectory()
        try Data().write(to: directory.appending(path: MoneySnapshot.erasingName))
        try MoneyStore.sampleSnapshot(now: .now, calendar: .current).save(in: directory)

        #expect(!exists(MoneySnapshot.erasingName, in: directory))
        guard case .loaded = MoneySnapshot.load(from: directory) else {
            Issue.record("The records saved after the failed delete didn't load")
            return
        }
    }

    @Test("If removing fails, the marker goes and the records stay")
    func removalFails() throws {
        let directory = try makeDirectory()
        try MoneyStore.sampleSnapshot(now: .now, calendar: .current).save(in: directory)
        // A backup that can't be removed: a folder holding a locked folder.
        let locked = directory.appending(path: "money-backup.json/locked")
        try FileManager.default.createDirectory(at: locked, withIntermediateDirectories: true)
        try Data().write(to: locked.appending(path: "file"))
        try FileManager.default.setAttributes([.posixPermissions: 0o555], ofItemAtPath: locked.path(percentEncoded: false))
        defer { try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: locked.path(percentEncoded: false)) }

        #expect(throws: (any Error).self) { try MoneySnapshot.deleteSaved(in: directory) }
        #expect(!exists(MoneySnapshot.erasingName, in: directory))
        #expect(exists("money.json", in: directory))
    }

    @Test("A recovery that fails keeps its marker, launch after launch, until it can finish")
    func failedRecoveryKeepsMarker() throws {
        let directory = try makeDirectory()
        try MoneyStore.sampleSnapshot(now: .now, calendar: .current).save(in: directory)
        // Interrupted delete, and a backup that can't be removed yet.
        let locked = directory.appending(path: "money-backup.json/locked")
        try FileManager.default.createDirectory(at: locked, withIntermediateDirectories: true)
        try Data().write(to: locked.appending(path: "file"))
        try FileManager.default.setAttributes([.posixPermissions: 0o555], ofItemAtPath: locked.path(percentEncoded: false))
        defer { try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: locked.path(percentEncoded: false)) }
        try Data().write(to: directory.appending(path: MoneySnapshot.erasingName))

        for _ in 1...3 {
            // Never the old records: reported damaged, which blocks writes and retries.
            guard case .damaged = MoneySnapshot.load(from: directory) else {
                Issue.record("A launch loaded data that was being deleted")
                return
            }
            #expect(exists(MoneySnapshot.erasingName, in: directory))
        }

        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: locked.path(percentEncoded: false))
        #expect(isEmpty(MoneySnapshot.load(from: directory)))
        #expect(try FileManager.default.contentsOfDirectory(atPath: directory.path(percentEncoded: false)).isEmpty)
    }

    @Test("If the marker can't be written, nothing is removed")
    func markerFails() throws {
        let directory = try makeDirectory()
        try MoneyStore.sampleSnapshot(now: .now, calendar: .current).save(in: directory)
        try FileManager.default.setAttributes([.posixPermissions: 0o555], ofItemAtPath: directory.path(percentEncoded: false))
        defer { try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: directory.path(percentEncoded: false)) }

        #expect(throws: (any Error).self) { try MoneySnapshot.deleteSaved(in: directory) }
        #expect(exists("money.json", in: directory))
    }
}

// MARK: Feature intro: staging

@MainActor
struct StagedRevealTests {
    @Test("Shows each stage in turn")
    func inOrder() async {
        var shown: [Int] = []
        await StagedReveal.run(from: 0, to: 5, reduceMotion: false) { _ in } show: { shown.append($0) }
        #expect(shown == [1, 2, 3, 4, 5])
    }

    @Test("A cancelled pause stops it there, without showing the next stage")
    func cancelledPause() async {
        var shown: [Int] = []
        await StagedReveal.run(from: 0, to: 5, reduceMotion: false) { next in
            if next == 3 { throw CancellationError() }
        } show: { shown.append($0) }
        #expect(shown == [1, 2])
    }

    @Test("Cancelled during a pause that doesn't throw, it still stops")
    func cancelledTask() async {
        var shown: [Int] = []
        await StagedReveal.run(from: 0, to: 5, reduceMotion: false) { next in
            if next == 2 { withUnsafeCurrentTask { $0?.cancel() } }
        } show: { shown.append($0) }
        #expect(shown == [1])
    }

    @Test("Run again, it carries on from what's shown")
    func resumes() async {
        var shown: [Int] = []
        await StagedReveal.run(from: 2, to: 5, reduceMotion: false) { _ in } show: { shown.append($0) }
        #expect(shown == [3, 4, 5])
        shown = []
        await StagedReveal.run(from: 5, to: 5, reduceMotion: false) { _ in } show: { shown.append($0) }
        #expect(shown.isEmpty)
    }

    @Test("With Reduce Motion, everything at once and no pauses")
    func reduceMotion() async {
        var shown: [Int] = []
        var paused = false
        await StagedReveal.run(from: 1, to: 5, reduceMotion: true) { _ in paused = true } show: { shown.append($0) }
        #expect(shown == [5])
        #expect(!paused)
    }
}

// MARK: Undo: its place travels with it

@MainActor
struct UndoPlaceTests {
    let now = Date(timeIntervalSince1970: 1_800_000_000)

    /// Five of one time, A to E, between a later and an older one.
    func makeStore() -> MoneyStore {
        let store = MoneyStore.sample(now: now)
        store.payments = [payment(store, "later", at: now.addingTimeInterval(1))]
            + ["A", "B", "C", "D", "E"].map { payment(store, $0, at: now) }
            + [payment(store, "older", at: now.addingTimeInterval(-1))]
        return store
    }

    func payment(_ store: MoneyStore, _ note: String, at date: Date, addedBy: String? = nil) -> Payment {
        var payment = Payment(amount: Money(minorUnits: 100, currencyCode: store.currencyCode), category: .groceries, cardID: addedBy == nil ? store.cards[0].id : SharedPlanService.remoteCardID, note: note, date: date)
        payment.addedBy = addedBy
        return payment
    }

    func notes(_ store: MoneyStore) -> [String] { store.payments.newestFirst().map(\.note) }

    @Test("The undo record knows the payment's neighbours")
    func recordCarriesPlace() throws {
        let store = makeStore()
        let ids = Dictionary(uniqueKeysWithValues: store.payments.map { ($0.note, $0.id) })
        store.delete(try #require(store.payments.first { $0.note == "C" }))
        guard case .deleted(_, _, let place) = store.lastChange else {
            Issue.record("No undo for the delete")
            return
        }
        #expect(place.previousID == ids["B"])
        #expect(place.nextID == ids["D"])
        #expect(place.index == 3)
    }

    @Test("A shared sync between delete and Undo doesn't move it")
    func sharedSyncInBetween() throws {
        let store = makeStore()
        store.delete(try #require(store.payments.first { $0.note == "C" }))
        // Partner payments arrive at the front and the back, at the same time as C.
        store.payments.insert(payment(store, "Sam 1", at: now, addedBy: "Sam"), at: 0)
        store.payments.insert(payment(store, "Sam 2", at: now, addedBy: "Sam"), at: 2)
        store.payments.append(payment(store, "Sam 3", at: now, addedBy: "Sam"))
        store.undoLastChange()

        let own = notes(store).filter { !$0.hasPrefix("Sam") }
        #expect(own == ["later", "E", "D", "C", "B", "A", "older"])
        // Exactly between its neighbours in the store, whatever else came in.
        let order = store.payments.map(\.note)
        let c = try #require(order.firstIndex(of: "C"))
        #expect(order[c + 1] == "D")
    }

    @Test("If the next one went, it goes after the previous one")
    func nextGone() throws {
        let store = makeStore()
        store.delete(try #require(store.payments.first { $0.note == "C" }))
        store.payments.removeAll { $0.note == "D" }
        store.undoLastChange()
        #expect(notes(store) == ["later", "E", "C", "B", "A", "older"])
    }

    @Test("If both neighbours went, it goes back to its old spot")
    func bothGone() throws {
        let store = makeStore()
        store.delete(try #require(store.payments.first { $0.note == "C" }))
        store.payments.removeAll { $0.note == "B" || $0.note == "D" }
        store.undoLastChange()
        // [later, A, E, C, older]: index 3, the same answer every time.
        #expect(store.payments.map(\.note) == ["later", "A", "E", "C", "older"])
    }

    @Test("Its old spot is past the end now: it goes last, never out of range")
    func clamped() {
        let place = UndoableChange.Place(of: UUID(), in: [])
        #expect(place.index(in: []) == 0)
        var far = place
        far.index = 40
        let store = makeStore()
        #expect(far.index(in: store.payments) == store.payments.count)
    }
}
