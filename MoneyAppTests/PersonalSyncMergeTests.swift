import Foundation
import Testing
@testable import MoneyApp

private actor InMemoryPersonalSyncTransport: PersonalSyncTransport {
    var accountID: String = "_user_A"
    var isAvailable: Bool = true
    var isOffline: Bool = false
    var records: [String: PersonalSyncRecord] = [:]
    var deletedKeys: Set<String> = []
    var version = 0
    var pushCount = 0

    func setAccount(_ id: String) { accountID = id }
    func setAvailable(_ value: Bool) { isAvailable = value }
    func setOffline(_ value: Bool) { isOffline = value }
    func injectRecord(_ record: PersonalSyncRecord) { records[record.key] = record }

    func accountIdentifier() async throws -> String {
        if isOffline { throw PersonalSyncError.offline }
        guard isAvailable else { throw PersonalSyncError.iCloudUnavailable }
        return accountID
    }

    func ensureZone() async throws {
        if isOffline { throw PersonalSyncError.offline }
        guard isAvailable else { throw PersonalSyncError.iCloudUnavailable }
    }

    func fetchChanges(since token: Data?) async throws -> PersonalSyncDelta {
        if isOffline { throw PersonalSyncError.offline }
        guard isAvailable else { throw PersonalSyncError.iCloudUnavailable }
        let nextToken = Data("tok-\(version)".utf8)
        return PersonalSyncDelta(
            upserts: Array(records.values),
            deletions: Array(deletedKeys),
            nextToken: nextToken,
            isFullFetch: true
        )
    }

    func push(upserts: [PersonalSyncRecord], deletions: [String]) async throws {
        if isOffline { throw PersonalSyncError.offline }
        guard isAvailable else { throw PersonalSyncError.iCloudUnavailable }
        pushCount += 1
        version += 1
        for rec in upserts {
            records[rec.key] = rec
            deletedKeys.remove(rec.key)
        }
        for key in deletions {
            records.removeValue(forKey: key)
            deletedKeys.insert(key)
        }
    }

    func deleteZone() async throws {
        records.removeAll()
        deletedKeys.removeAll()
    }
}

private final class TestClock: @unchecked Sendable {
    var now: Date
    init(_ now: Date) { self.now = now }
}

struct PersonalSyncMergeTests {
    @Test func independentChangesAndDeletes() {
        #expect(PersonalSyncMerge.resolve(base: 1, local: 1, remote: 2) == .merged(2))
        #expect(PersonalSyncMerge.resolve(base: 1, local: 2, remote: 1) == .merged(2))
        #expect(PersonalSyncMerge.resolve(base: 1, local: nil, remote: 1) == .merged(nil))
        #expect(PersonalSyncMerge.resolve(base: 1, local: 1, remote: nil) == .merged(nil))
        #expect(PersonalSyncMerge.resolve(base: 1, local: nil, remote: nil) == .merged(nil))
        #expect(PersonalSyncMerge.resolve(base: nil, local: 1, remote: nil) == .merged(1))
    }

    @Test func concurrentChangesNeverSilentlyOverwrite() {
        #expect(PersonalSyncMerge.resolve(base: 1, local: 2, remote: 3) == .conflict(local: 2, remote: 3))
        #expect(PersonalSyncMerge.resolve(base: 1, local: nil, remote: 2) == .conflict(local: nil, remote: 2))
        #expect(PersonalSyncMerge.resolve(base: nil, local: 2, remote: 3) == .conflict(local: 2, remote: 3))
    }

    @Test func exhaustiveSmallStateSpace() {
        let values: [Int?] = [nil, 0, 1, 2, 3]
        for base in values {
            for local in values {
                for remote in values {
                    let result = PersonalSyncMerge.resolve(base: base, local: local, remote: remote)
                    if local == remote { #expect(result == .merged(local)) }
                    else if local == base { #expect(result == .merged(remote)) }
                    else if remote == base { #expect(result == .merged(local)) }
                    else { #expect(result == .conflict(local: local, remote: remote)) }
                }
            }
        }
    }

    @Test @MainActor func twoDeviceSyncAndDeletionTombstones() async throws {
        let transport = InMemoryPersonalSyncTransport()
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }

        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let card = Card(name: "Main", currencyCode: "GBP", tint: .violet, openingBalance: 100_000)
        let payment = Payment(amount: Money(minorUnits: 500, currencyCode: "GBP"), category: .eatingOut, cardID: card.id, note: "Latte", date: now)
        let plan = SpendingPlan(limit: Money(minorUnits: 100_000, currencyCode: "GBP"), start: now, end: now.addingTimeInterval(86_400 * 14), cycleOpeningCash: 100_000)

        let syncA = PersonalSyncService(transport: transport, stateURL: folder.appending(path: "syncA.json"), clock: { now }, featureEnabled: true)
        let storeA = MoneyStore(snapshot: MoneySnapshot(cards: [card], payments: [payment], bills: [], plan: plan, checkItems: []), now: now, personalSync: syncA)

        let syncB = PersonalSyncService(transport: transport, stateURL: folder.appending(path: "syncB.json"), clock: { now.addingTimeInterval(60) }, featureEnabled: true)
        let storeB = MoneyStore(snapshot: .empty(currencyCode: "GBP", now: now, calendar: .current), now: now, personalSync: syncB)

        // Device A enables sync and pushes its ledger.
        await syncA.setEnabled(true, store: storeA)
        #expect(syncA.status == .upToDate(now))
        #expect(await transport.pushCount == 1)

        // Device B enables sync on an empty ledger and receives Device A's data.
        await syncB.setEnabled(true, store: storeB)
        #expect(storeB.cards.map(\.id) == [card.id])
        #expect(storeB.payments.map(\.id) == [payment.id])

        // Re-syncing unchanged data performs no redundant CloudKit push.
        let pushesBefore = await transport.pushCount
        #expect(await syncB.syncNow(store: storeB))
        #expect(await transport.pushCount == pushesBefore)

        // Device A deletes the payment; tombstone propagates to Device B.
        storeA.payments.removeAll()
        #expect(await syncA.syncNow(store: storeA))
        #expect(await syncB.syncNow(store: storeB))
        #expect(storeB.payments.isEmpty)
    }

    @Test @MainActor func editDeleteConflictPreservesEditedRecordAndNewerWins() async throws {
        let transport = InMemoryPersonalSyncTransport()
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }

        let clockA = TestClock(Date(timeIntervalSince1970: 1_800_000_000))
        let clockB = TestClock(Date(timeIntervalSince1970: 1_800_000_000))
        let card = Card(name: "Main", currencyCode: "GBP", tint: .violet, openingBalance: 100_000)
        let payment = Payment(amount: Money(minorUnits: 500, currencyCode: "GBP"), category: .eatingOut, cardID: card.id, note: "Original", date: clockA.now)
        let plan = SpendingPlan(limit: Money(minorUnits: 100_000, currencyCode: "GBP"), start: clockA.now, end: clockA.now.addingTimeInterval(86_400 * 14), cycleOpeningCash: 100_000)

        let syncA = PersonalSyncService(transport: transport, stateURL: folder.appending(path: "syncA.json"), clock: { clockA.now }, featureEnabled: true)
        let storeA = MoneyStore(snapshot: MoneySnapshot(cards: [card], payments: [payment], bills: [], plan: plan, checkItems: []), now: clockA.now, personalSync: syncA)
        let syncB = PersonalSyncService(transport: transport, stateURL: folder.appending(path: "syncB.json"), clock: { clockB.now }, featureEnabled: true)
        let storeB = MoneyStore(snapshot: .empty(currencyCode: "GBP", now: clockB.now, calendar: .current), now: clockB.now, personalSync: syncB)

        await syncA.setEnabled(true, store: storeA)
        await syncB.setEnabled(true, store: storeB)

        // Offline: Device A deletes payment; Device B edits its note.
        clockA.now = clockA.now.addingTimeInterval(100)
        clockB.now = clockB.now.addingTimeInterval(200)
        storeA.payments.removeAll()
        storeB.payments[0].note = "Edited offline"

        #expect(await syncA.syncNow(store: storeA))
        #expect(await syncB.syncNow(store: storeB))
        // Edit/delete conflict preserves the edited payment instead of losing it.
        #expect(storeB.payments.first?.note == "Edited offline")
        #expect(syncB.conflictCount >= 1)

        // Device A syncs and recovers the edited payment.
        #expect(await syncA.syncNow(store: storeA))
        #expect(storeA.payments.first?.note == "Edited offline")

        // Concurrent edits: newer timestamp wins, older snapshot never overwrites newer data.
        clockA.now = clockA.now.addingTimeInterval(500)
        clockB.now = clockB.now.addingTimeInterval(100)
        storeA.payments[0].note = "Newer edit"
        storeB.payments[0].note = "Older edit"
        #expect(await syncA.syncNow(store: storeA))
        #expect(await syncB.syncNow(store: storeB))
        #expect(storeB.payments.first?.note == "Newer edit")
    }

    @Test @MainActor func accountSwitchUnavailableAndDisableKeepLocalDataSafe() async throws {
        let transport = InMemoryPersonalSyncTransport()
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }

        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let card = Card(name: "Main", currencyCode: "GBP", tint: .violet, openingBalance: 50_000)
        let plan = SpendingPlan(limit: Money(minorUnits: 50_000, currencyCode: "GBP"), start: now, end: now.addingTimeInterval(86_400 * 14), cycleOpeningCash: 50_000)

        let sync = PersonalSyncService(transport: transport, stateURL: folder.appending(path: "sync.json"), clock: { now }, featureEnabled: true)
        let store = MoneyStore(snapshot: MoneySnapshot(cards: [card], payments: [], bills: [], plan: plan, checkItems: []), now: now, personalSync: sync)

        await sync.setEnabled(true, store: store)
        #expect(sync.status == .upToDate(now))

        // Account switch pauses sync without leaking or wiping local data.
        await transport.setAccount("_user_B")
        #expect(await sync.syncNow(store: store) == false)
        #expect(sync.status == .accountChanged)
        #expect(store.cards.map(\.id) == [card.id])

        // Re-link binds the new account cleanly.
        await sync.relinkAccount(store: store)
        #expect(sync.status == .upToDate(now))

        // Unavailable iCloud and offline states keep local data intact.
        await transport.setAvailable(false)
        #expect(await sync.syncNow(store: store) == false)
        #expect(sync.status == .unavailable)
        #expect(store.cards.count == 1)

        await transport.setAvailable(true)
        await transport.setOffline(true)
        #expect(await sync.syncNow(store: store) == false)
        #expect(sync.status == .offline)

        // Disabling sync preserves all local data.
        await sync.setEnabled(false, store: store)
        #expect(sync.status == .disabled)
        #expect(store.cards.count == 1)
    }
}
