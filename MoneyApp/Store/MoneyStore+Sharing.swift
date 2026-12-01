@preconcurrency import CloudKit
import Foundation

extension MoneyStore {
    /// Upload this phone's changes, then bring in everyone else's.
    /// Safe to call often: overlapping calls are dropped and nothing is sent when nothing changed.
    func syncSharedPlan() async {
        guard !recoveryRequired, sharing.isActive, sharing.beginSync() else { return }
        var failure: (any Error)?
        do {
            try await sharing.upload(payments: payments, plan: plan)
            let changes = try await sharing.download()
            applyShared(changes)
        } catch {
            failure = error
            if !sharing.isActive { removeSharedPayments() }
        }
        if sharing.endSync(error: failure) {
            await syncSharedPlan()
        }
    }

    func acceptShare(_ metadata: CKShare.Metadata) async {
        guard !recoveryRequired else { return }
        do {
            try await sharing.accept(metadata)
            await syncSharedPlan()
            sharedWelcome = SharedPlanWelcome(ownerName: metadata.ownerIdentity.nameComponents?.formatted())
        } catch {
            sharing.report(error)
        }
    }

    func stopSharing() async {
        do {
            try await sharing.stop()
            removeSharedPayments()
        } catch {
            sharing.report(error)
        }
    }

    /// Payments other people added, counted toward the shared plan.
    var sharedPaymentCount: Int {
        payments.count { $0.addedBy != nil }
    }

    private func applyShared(_ changes: SharedPlanService.Changes) {
        guard !changes.isEmpty else { return }
        for payment in changes.upserts {
            if let index = payments.firstIndex(where: { $0.id == payment.id }) {
                payments[index] = payment
            } else {
                payments.append(payment)
            }
        }
        let deleted = Set(changes.deletions)
        payments.removeAll { $0.addedBy != nil && deleted.contains($0.id) }
        if let shared = changes.plan {
            plan.limit = shared.limit
            plan.start = shared.start
            plan.end = shared.end
        }
        persist()
    }

    private func removeSharedPayments() {
        guard sharedPaymentCount > 0 else { return }
        payments.removeAll { $0.addedBy != nil }
        persist()
    }
}
