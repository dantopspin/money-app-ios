@preconcurrency import CloudKit
import Foundation

extension MoneyStore {
    /// Upload this phone's changes, then bring in everyone else's.
    /// Safe to call often: overlapping calls are dropped and nothing is sent when nothing changed.
    func syncSharedPlan() async {
        guard !isWriteBlocked, sharing.isActive, sharing.beginSync() else { return }
        var failure: (any Error)?
        do {
            try commitDurably(scheduleSharing: false)
            try await sharing.upload(payments: payments, plan: plan)
            let changes = try await sharing.download()
            try applyShared(changes)
            try commitDurably(scheduleSharing: false)
            try sharing.acknowledge(changes)
        } catch {
            failure = error
            if !sharing.isActive { removeSharedPayments() }
        }
        if sharing.endSync(error: failure) {
            await syncSharedPlan()
        }
    }

    func acceptShare(_ metadata: CKShare.Metadata) async {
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

    private func applyShared(_ changes: SharedPlanService.Changes) throws {
        guard !changes.isEmpty else { return }
        guard changes.plan.map({ $0.currencyCode == currencyCode }) ?? true,
              changes.upserts.allSatisfy({ payment in
                  payment.planAmount.currencyCode == currencyCode && payment.kind != .move && payment.amount.minorUnits > 0 && !payments.contains { $0.id == payment.id && $0.addedBy == nil }
              }) else {
            throw SharedPlanService.SharingError.incompleteSync
        }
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
            if shared.currencyCode == plan.currencyCode {
                plan.limit = shared.limit
                plan.start = shared.start
                plan.end = shared.end
                plan.rhythm = shared.rhythm ?? plan.rhythm
                // A participant's limit is the owner's, not derived from this
                // phone's cards, so it must not be recomputed on the next save.
                plan.cycleOpeningCash = nil
            } else {
                // Taking the owner's limit would reinterpret every amount already
                // saved here as if it had been in their currency all along.
                post(.sharedCurrencyMismatch(shared: shared.currencyCode, mine: plan.currencyCode))
            }
        }
    }

    private func removeSharedPayments() {
        guard sharedPaymentCount > 0 else { return }
        payments.removeAll { $0.addedBy != nil }
        persist()
    }
}
