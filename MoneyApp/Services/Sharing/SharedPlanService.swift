@preconcurrency import CloudKit
import Foundation
import Observation

/// A plan shared with other people through iCloud (CloudKit zone sharing).
@MainActor
@Observable
final class SharedPlanService {
    struct State: Codable, Equatable {
        enum Role: String, Codable {
            case owner
            case participant
        }

        var role: Role
        var zoneName: String
        var zoneOwnerName: String
        var planName: String
        /// Payments dated before this stay private to this phone.
        var joinedOn: Date
        var changeToken: Data?
        /// What this device last uploaded per payment, so only changes are sent.
        var uploaded: [UUID: String] = [:]
        var uploadedPlan: String?
    }

    struct Changes {
        var upserts: [Payment] = []
        var deletions: [UUID] = []
        var plan: SpendingPlan?

        var isEmpty: Bool { upserts.isEmpty && deletions.isEmpty && plan == nil }
    }

    enum SharingError: LocalizedError {
        case notSignedIn
        case stopped
        case incompleteSync

        var errorDescription: String? {
            switch self {
            case .notSignedIn: String(localized: "Sign in to iCloud in Settings to share a plan.")
            case .stopped: String(localized: "This shared plan was stopped by its owner.")
            case .incompleteSync: String(localized: "Some shared changes could not be synced. Try again.")
            }
        }
    }

    static let containerID = "iCloud.com.dantopspin.moneyapp"
    static let zoneName = "SharedPlan"
    /// The card other people's payments are filed under (it isn't one of yours).
    nonisolated static let remoteCardID = UUID(uuidString: "5A5A5A5A-0000-4000-8000-000000000001") ?? UUID()
    static let displayNameKey = "sharedPlanDisplayName"
    private static let stateKey = "sharedPlanState"
    /// Safely below CloudKit's 400-record per-request limit.
    private static let maxBatchSize = 200

    private(set) var state: State?
    private(set) var share: CKShare?
    private(set) var isSyncing = false
    private(set) var lastSynced: Date?
    var lastError: String?

    var container: CKContainer {
        CKContainer(identifier: SharedPlanService.containerID)
    }

    init() {
        state = Self.loadState()
    }

    var isActive: Bool { state != nil }
    var isOwner: Bool { state?.role == .owner }

    var displayName: String {
        let saved = UserDefaults.standard.string(forKey: Self.displayNameKey)?.trimmingCharacters(in: .whitespaces) ?? ""
        return saved.isEmpty ? String(localized: "Me") : saved
    }

    var otherParticipants: [CKShare.Participant] {
        guard let share else { return [] }
        return share.participants.filter { $0 != share.currentUserParticipant }
    }

    private var database: CKDatabase {
        state?.role == .participant ? container.sharedCloudDatabase : container.privateCloudDatabase
    }

    private var zoneID: CKRecordZone.ID? {
        state.map { CKRecordZone.ID(zoneName: $0.zoneName, ownerName: $0.zoneOwnerName) }
    }

    private func isSameSession(_ state: State, zoneID: CKRecordZone.ID) -> Bool {
        self.state?.joinedOn == state.joinedOn && self.zoneID == zoneID
    }

    // MARK: Starting and stopping

    func createShare(plan: SpendingPlan, planName: String) async throws -> CKShare {
        if let share { return share }
        guard try await container.accountStatus() == .available else { throw SharingError.notSignedIn }

        let zone = CKRecordZone(zoneName: Self.zoneName)
        _ = try await container.privateCloudDatabase.modifyRecordZones(saving: [zone], deleting: [])

        let newShare = CKShare(recordZoneID: zone.zoneID)
        newShare[CKShare.SystemFieldKey.title] = planName as CKRecordValue
        newShare.publicPermission = .none
        let planRecord = CloudRecords.record(for: plan, name: planName, zoneID: zone.zoneID)
        let result = try await container.privateCloudDatabase.modifyRecords(saving: [newShare, planRecord], deleting: [], savePolicy: .allKeys)
        for (_, saved) in result.saveResults { _ = try saved.get() }

        state = State(
            role: .owner,
            zoneName: zone.zoneID.zoneName,
            zoneOwnerName: zone.zoneID.ownerName,
            planName: planName,
            joinedOn: plan.start,
            uploadedPlan: CloudRecords.signature(of: plan)
        )
        share = newShare
        saveState()
        return newShare
    }

    func accept(_ metadata: CKShare.Metadata) async throws {
        let accepted = try await container.accept(metadata)
        let zoneID = accepted.recordID.zoneID
        state = State(
            role: .participant,
            zoneName: zoneID.zoneName,
            zoneOwnerName: zoneID.ownerName,
            planName: (accepted[CKShare.SystemFieldKey.title] as? String) ?? String(localized: "Shared plan"),
            joinedOn: .now
        )
        share = accepted
        saveState()
    }

    func stop() async throws {
        guard let state, let zoneID else { return }
        switch state.role {
        case .owner:
            _ = try await container.privateCloudDatabase.modifyRecordZones(saving: [], deleting: [zoneID])
        case .participant:
            let shareID = share?.recordID ?? CKRecord.ID(recordName: CKRecordNameZoneWideShare, zoneID: zoneID)
            _ = try await container.sharedCloudDatabase.modifyRecords(saving: [], deleting: [shareID])
        }
        clear()
    }

    func loadShare() async {
        guard share == nil, let snapshot = state, let zoneID else { return }
        let id = CKRecord.ID(recordName: CKRecordNameZoneWideShare, zoneID: zoneID)
        let fetched = try? await database.record(for: id) as? CKShare
        guard isSameSession(snapshot, zoneID: zoneID) else { return }
        share = fetched
    }

    // MARK: Sync

    func upload(payments: [Payment], plan: SpendingPlan) async throws {
        guard var state, let zoneID else { return }
        let mine = payments.filter { $0.addedBy == nil && $0.date >= state.joinedOn && plan.contains($0.date) }
        let changed = mine.filter { state.uploaded[$0.id] != CloudRecords.signature(of: $0) }
        let stillHere = Set(payments.filter { $0.addedBy == nil }.map(\.id))
        let removed = state.uploaded.keys.filter { !stillHere.contains($0) }

        let planSignature = CloudRecords.signature(of: plan)
        let needsPlanUpload = state.role == .owner && state.uploadedPlan != planSignature

        guard !changed.isEmpty || !removed.isEmpty || needsPlanUpload else { return }

        var pendingSaves: [(Payment?, CKRecord)] = changed.map {
            ($0, CloudRecords.record(for: $0, addedBy: displayName, zoneID: zoneID))
        }
        if needsPlanUpload {
            pendingSaves.append((nil, CloudRecords.record(for: plan, name: state.planName, zoneID: zoneID)))
        }
        let pendingDeletes = removed.map { ($0, CKRecord.ID(recordName: $0.uuidString, zoneID: zoneID)) }

        var saveOffset = 0
        var deleteOffset = 0
        var incomplete = false

        while saveOffset < pendingSaves.count || deleteOffset < pendingDeletes.count {
            let saveEnd = min(saveOffset + Self.maxBatchSize, pendingSaves.count)
            let remainingBudget = Self.maxBatchSize - (saveEnd - saveOffset)
            let deleteEnd = min(deleteOffset + remainingBudget, pendingDeletes.count)

            let saveSlice = pendingSaves[saveOffset..<saveEnd]
            let deleteSlice = pendingDeletes[deleteOffset..<deleteEnd]
            saveOffset = saveEnd
            deleteOffset = deleteEnd

            let result = try await database.modifyRecords(
                saving: saveSlice.map(\.1),
                deleting: deleteSlice.map(\.1),
                savePolicy: .allKeys
            )

            guard isSameSession(state, zoneID: zoneID) else { return }

            for (payment, record) in saveSlice {
                if let saved = result.saveResults[record.recordID], (try? saved.get()) != nil {
                    if let payment {
                        state.uploaded[payment.id] = CloudRecords.signature(of: payment)
                    } else {
                        state.uploadedPlan = planSignature
                    }
                } else {
                    incomplete = true
                }
            }

            for (id, recordID) in deleteSlice {
                switch result.deleteResults[recordID] {
                case .some(.success):
                    state.uploaded[id] = nil
                case .some(.failure(let error)) where (error as? CKError)?.code == .unknownItem:
                    state.uploaded[id] = nil
                default:
                    incomplete = true
                }
            }

            self.state = state
            saveState()
        }

        if incomplete { throw SharingError.incompleteSync }
    }

    func download() async throws -> Changes {
        try await download(allowTokenReset: true)
    }

    private func download(allowTokenReset: Bool) async throws -> Changes {
        guard var state, let zoneID else { return Changes() }
        var changes = Changes()
        var token = state.changeToken.flatMap {
            try? NSKeyedUnarchiver.unarchivedObject(ofClass: CKServerChangeToken.self, from: $0)
        }
        var incomplete = false

        do {
            var moreComing = true
            while moreComing {
                let batch = try await database.recordZoneChanges(inZoneWith: zoneID, since: token)
                guard isSameSession(state, zoneID: zoneID) else { return Changes() }

                var batchFailed = false
                for (_, result) in batch.modificationResultsByID {
                    guard let record = try? result.get().record else {
                        batchFailed = true
                        incomplete = true
                        continue
                    }
                    let isMine = record.creatorUserRecordID?.recordName == CKCurrentUserDefaultName
                    if record.recordType == CloudRecords.planType {
                        if state.role == .participant, let plan = CloudRecords.plan(from: record) {
                            changes.plan = plan
                        }
                    } else if !isMine, let payment = CloudRecords.payment(from: record, remoteCardID: Self.remoteCardID) {
                        changes.upserts.append(payment)
                    }
                }
                changes.deletions += batch.deletions
                    .filter { $0.recordType == CloudRecords.paymentType }
                    .compactMap { UUID(uuidString: $0.recordID.recordName) }

                // Only advance the server change token when every modification in the
                // batch decoded cleanly; otherwise the next sync will retry it.
                if !batchFailed {
                    token = batch.changeToken
                }
                moreComing = batch.moreComing && !batchFailed
            }
        } catch let error as CKError where error.code == .changeTokenExpired && allowTokenReset {
            guard isSameSession(state, zoneID: zoneID) else { return Changes() }
            state.changeToken = nil
            self.state = state
            saveState()
            return try await download(allowTokenReset: false)
        } catch let error as CKError where [.zoneNotFound, .userDeletedZone, .unknownItem].contains(error.code) {
            guard isSameSession(state, zoneID: zoneID) else { return Changes() }
            clear()
            throw SharingError.stopped
        }

        guard isSameSession(state, zoneID: zoneID) else { return Changes() }
        state.changeToken = token.flatMap {
            try? NSKeyedArchiver.archivedData(withRootObject: $0, requiringSecureCoding: true)
        }
        self.state = state
        saveState()
        if incomplete { throw SharingError.incompleteSync }
        lastSynced = .now
        return changes
    }

    @ObservationIgnored private var needsAnotherPass = false

    func beginSync() -> Bool {
        guard !isSyncing else {
            needsAnotherPass = true
            return false
        }
        isSyncing = true
        return true
    }

    func endSync(error: (any Error)?) -> Bool {
        isSyncing = false
        lastError = error?.localizedDescription
        defer { needsAnotherPass = false }
        return error == nil && needsAnotherPass
    }

    func report(_ error: any Error) {
        lastError = error.localizedDescription
    }

    // MARK: Persistence

    private func clear() {
        state = nil
        share = nil
        UserDefaults.standard.removeObject(forKey: Self.stateKey)
    }

    private func saveState() {
        guard let state, let data = try? JSONEncoder().encode(state) else { return }
        UserDefaults.standard.set(data, forKey: Self.stateKey)
    }

    private static func loadState() -> State? {
        guard let data = UserDefaults.standard.data(forKey: stateKey) else { return nil }
        return try? JSONDecoder().decode(State.self, from: data)
    }
}
