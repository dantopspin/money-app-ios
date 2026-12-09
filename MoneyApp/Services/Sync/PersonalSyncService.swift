import Foundation
import Observation

/// Local-first private iCloud synchronization engine for the user's personal ledger.
///
/// - Uses the dedicated `PersonalLedger` private CloudKit zone (never shared).
/// - Completely independent from `SharedPlanService`.
/// - Persists three-way merge base payloads, timestamps, and tombstones locally.
/// - Never silently overwrites newer financial data with older snapshots.
/// - Protects against Apple ID switches by binding sync checkpoints to `userRecordID`.
@MainActor
@Observable
final class PersonalSyncService {
    /// Private iCloud sync is deferred for this iPhone-only local-first release.
    /// Keeping this gate here preserves unit-test coverage of merge/conflict invariants
    /// while preventing any runtime CloudKit calls, sync triggers, or checkpoint writes.
    nonisolated static let isFeatureEnabled = false

    enum Status: Equatable, Sendable {
        case disabled
        case idle
        case syncing
        case upToDate(Date)
        case offline
        case unavailable
        case accountChanged
        case error(String)
    }

    private let transport: any PersonalSyncTransport
    private let stateURL: URL
    private let clock: @Sendable () -> Date
    private let featureEnabled: Bool
    private var state: PersonalSyncState
    private var syncTask: Task<Void, Never>?
    private var debounceTask: Task<Void, Never>?

    private(set) var status: Status
    private(set) var lastSyncedAt: Date?
    private(set) var conflictCount: Int = 0
    /// In-memory cache of remote records seen since last full fetch so incremental deltas merge accurately.
    private var remoteCache: [String: PersonalSyncRecord] = [:]

    var isEnabled: Bool { featureEnabled && state.isEnabled }
    var isSyncing: Bool { status == .syncing }

    init(
        transport: any PersonalSyncTransport = CloudKitPersonalSyncTransport(),
        stateURL: URL = PersonalSyncState.fileURL,
        clock: @escaping @Sendable () -> Date = { .now },
        featureEnabled: Bool = PersonalSyncService.isFeatureEnabled
    ) {
        self.transport = transport
        self.stateURL = stateURL
        self.clock = clock
        self.featureEnabled = featureEnabled
        if !featureEnabled {
            self.state = PersonalSyncState()
            self.lastSyncedAt = nil
            self.status = .disabled
            return
        }
        let loaded = PersonalSyncState.load(from: stateURL)
        self.state = loaded
        self.lastSyncedAt = loaded.lastSyncedAt
        if !loaded.isEnabled {
            self.status = .disabled
        } else if let synced = loaded.lastSyncedAt {
            self.status = .upToDate(synced)
        } else {
            self.status = .idle
        }
    }

    /// Enable or disable private iCloud sync. Disabling keeps all local data intact.
    func setEnabled(_ enabled: Bool, store: MoneyStore) async {
        guard featureEnabled else {
            status = .disabled
            return
        }
        debounceTask?.cancel()
        if !enabled {
            syncTask?.cancel()
            state.isEnabled = false
            status = .disabled
            try? state.save(to: stateURL)
            return
        }
        state.isEnabled = true
        status = .idle
        try? state.save(to: stateURL)
        _ = await syncNow(store: store)
    }

    /// Re-links sync after an iCloud account switch by resetting cloud checkpoints while preserving local data.
    func relinkAccount(store: MoneyStore) async {
        guard featureEnabled else { return }
        state.accountRecordName = nil
        state.zoneChangeToken = nil
        state.basePayloads = [:]
        state.tombstones = [:]
        remoteCache = [:]
        state.isEnabled = true
        try? state.save(to: stateURL)
        _ = await syncNow(store: store)
    }

    /// Debounced background sync triggered after local mutations.
    func scheduleSync(store: MoneyStore) {
        guard featureEnabled, state.isEnabled, !store.isWriteBlocked else { return }
        debounceTask?.cancel()
        debounceTask = Task { @MainActor [weak self, weak store] in
            do {
                try await Task.sleep(for: .seconds(2))
            } catch {
                return
            }
            guard let self, let store, self.state.isEnabled else { return }
            _ = await self.syncNow(store: store)
        }
    }

    /// Clears sync checkpoints during "Delete all data" so old cloud data does not resurrect wiped local data.
    func handleDeleteAll(clearCloud: Bool) async {
        debounceTask?.cancel()
        syncTask?.cancel()
        let wasEnabled = featureEnabled && state.isEnabled
        if clearCloud && wasEnabled {
            try? await transport.deleteZone()
        }
        state = PersonalSyncState()
        remoteCache = [:]
        lastSyncedAt = nil
        conflictCount = 0
        status = .disabled
        PersonalSyncState.delete(at: stateURL)
    }

    /// Performs a full local-first three-way reconciliation cycle with the private CloudKit zone.
    @discardableResult
    func syncNow(store: MoneyStore) async -> Bool {
        guard featureEnabled, state.isEnabled, !store.isWriteBlocked else { return false }
        guard status != .syncing else { return false }

        status = .syncing
        let now = clock()

        do {
            // 1. Verify iCloud account identity and guard against Apple ID switches.
            let accountID = try await transport.accountIdentifier()
            if let bound = state.accountRecordName, bound != accountID {
                status = .accountChanged
                return false
            }

            // 2. Ensure private zone exists and fetch remote delta.
            try await transport.ensureZone()
            let delta = try await transport.fetchChanges(since: state.zoneChangeToken)
            for record in delta.upserts {
                if record.schemaVersion > MoneySnapshot.currentVersion {
                    throw PersonalSyncError.newerSchema(record.schemaVersion)
                }
            }

            if delta.isFullFetch {
                remoteCache = [:]
            }
            for record in delta.upserts {
                remoteCache[record.key] = record
            }
            for deletedKey in delta.deletions {
                remoteCache.removeValue(forKey: deletedKey)
            }

            // 3. Snapshot current local records and update per-record timestamps for locally changed payloads.
            let snapshotBeforeMerge = store.snapshot
            var timestamps = state.localUpdatedAt
            let rawLocal = try PersonalSyncCodec.records(from: snapshotBeforeMerge, timestamps: timestamps, now: now)
            for (key, rec) in rawLocal {
                if state.basePayloads[key] != rec.payload {
                    timestamps[key] = now
                }
            }
            let localRecords = try PersonalSyncCodec.records(from: snapshotBeforeMerge, timestamps: timestamps, now: now)

            // 4. Three-way merge every key across base, local, and remote.
            let allKeys = Set(state.basePayloads.keys)
                .union(localRecords.keys)
                .union(remoteCache.keys)

            var mergedRecords: [String: PersonalSyncRecord] = [:]
            var toPushUpserts: [PersonalSyncRecord] = []
            var toPushDeletions: [String] = []
            var resolvedConflicts = 0
            var localChanged = false

            let localIsFreshEmpty = snapshotBeforeMerge.cards.isEmpty
                && snapshotBeforeMerge.payments.isEmpty
                && snapshotBeforeMerge.bills.isEmpty
                && state.basePayloads.isEmpty

            for key in allKeys.sorted() {
                let baseData = state.basePayloads[key]
                let localRec = localRecords[key]
                let remoteRec = remoteCache[key]

                // First-time sync on an empty device should adopt remote meta/data instead of conflicting.
                if localIsFreshEmpty, let remoteRec {
                    mergedRecords[key] = remoteRec
                    if localRec?.payload != remoteRec.payload { localChanged = true }
                    continue
                }

                let resolution = PersonalSyncMerge.resolve(
                    base: baseData,
                    local: localRec?.payload,
                    remote: remoteRec?.payload
                )

                switch resolution {
                case .merged(let winningPayload):
                    guard let winningPayload else {
                        // Record deleted cleanly on one or both sides.
                        if remoteRec != nil {
                            toPushDeletions.append(key)
                        }
                        if localRec != nil {
                            localChanged = true
                        }
                        continue
                    }
                    if localRec?.payload == winningPayload, let localRec {
                        mergedRecords[key] = localRec
                        if remoteRec?.payload != winningPayload {
                            toPushUpserts.append(localRec)
                        }
                    } else if let remoteRec {
                        mergedRecords[key] = remoteRec
                        if localRec?.payload != winningPayload {
                            localChanged = true
                        }
                    }

                case .conflict(let localPayload, let remotePayload):
                    resolvedConflicts += 1
                    switch (localPayload, remotePayload) {
                    case (.some, .none):
                        // Edit vs remote delete: preserve the edited record (fail-safe against data loss).
                        if let localRec {
                            mergedRecords[key] = localRec
                            toPushUpserts.append(localRec)
                        }
                    case (.none, .some):
                        // Local delete vs remote edit: preserve the remote edit (fail-safe against data loss).
                        if let remoteRec {
                            mergedRecords[key] = remoteRec
                            localChanged = true
                        }
                    case (.some, .some):
                        // Concurrent edits: never overwrite newer data with an older snapshot.
                        if let localRec, let remoteRec {
                            if remoteRec.updatedAt > localRec.updatedAt {
                                mergedRecords[key] = remoteRec
                                localChanged = true
                            } else {
                                mergedRecords[key] = localRec
                                toPushUpserts.append(localRec)
                            }
                        }
                    case (.none, .none):
                        break
                    }
                }
            }

            // 5. Validate merged ledger as a whole before committing anything locally or remotely.
            if localChanged {
                guard let mergedSnapshot = PersonalSyncCodec.snapshot(
                    from: mergedRecords,
                    preservingCheckItems: store.checkItems
                ) else {
                    throw PersonalSyncError.corruptedRemoteData
                }
                guard store.applySyncedSnapshot(mergedSnapshot) else {
                    throw PersonalSyncError.cloudError(String(localized: "Could not save synced data to this device."))
                }
            }

            // 6. Push only changed records & deletions to CloudKit (idempotent).
            if !toPushUpserts.isEmpty || !toPushDeletions.isEmpty {
                try await transport.push(upserts: toPushUpserts, deletions: toPushDeletions)
                for rec in toPushUpserts {
                    remoteCache[rec.key] = rec
                }
                for key in toPushDeletions {
                    remoteCache.removeValue(forKey: key)
                }
            }

            // 7. Commit durable checkpoint ONLY after both local and remote updates succeeded.
            state.accountRecordName = accountID
            state.zoneChangeToken = delta.nextToken ?? state.zoneChangeToken
            state.basePayloads = Dictionary(uniqueKeysWithValues: mergedRecords.map { ($0.key, $0.value.payload) })
            state.localUpdatedAt = Dictionary(uniqueKeysWithValues: mergedRecords.map { ($0.key, $0.value.updatedAt) })
            state.tombstones = [:]
            state.lastSyncedAt = now
            try state.save(to: stateURL)

            lastSyncedAt = now
            conflictCount += resolvedConflicts
            status = .upToDate(now)
            return true
        } catch let error as PersonalSyncError {
            switch error {
            case .iCloudUnavailable: status = .unavailable
            case .accountChanged: status = .accountChanged
            case .offline: status = .offline
            default: status = .error(error.localizedDescription)
            }
            return false
        } catch {
            status = .error(error.localizedDescription)
            return false
        }
    }
}
