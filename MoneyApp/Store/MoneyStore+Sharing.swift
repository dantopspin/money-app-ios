@preconcurrency import CloudKit
import Foundation

extension MoneyStore {
    /// Upload this phone's changes, then bring in everyone else's.
    /// Safe to call often: overlapping calls are coalesced into one follow-up pass.
    func syncSharedPlan() async {
        guard sharing.isActive, sharing.beginSync() else { return }
        while true {
            var failure: (any Error)?
            do {
                try await sharing.upload(payments: payments, plan: plan)
                let changes = try await sharing.download()
                applyShared(changes)
            } catch {
                failure = error
                if !sharing.isActive { removeSharedPayments() }
            }
            let shouldRunAgain = sharing.endSync(error: failure)
            guard shouldRunAgain, sharing.isActive, sharing.beginSync() else { break }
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

    func applyShared(_ changes: SharedPlanService.Changes) {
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
            if shared.currencyCode == plan.currencyCode {
                plan.limit = shared.limit
                plan.start = shared.start
                plan.end = shared.end
                plan.rhythm = shared.rhythm ?? plan.rhythm
                plan.cycleOpeningCash = nil
                if let currentSetAside = plan.setAside {
                    let clamped = min(currentSetAside, maxSetAside)
                    plan.setAside = clamped == 0 ? nil : clamped
                }
            } else {
                post(.sharedCurrencyMismatch(shared: shared.currencyCode, mine: plan.currencyCode))
            }
        }
        // Remote changes are already in iCloud; don't schedule a redundant sync loop.
        persist(syncShared: false)
    }

    private func removeSharedPayments() {
        guard sharedPaymentCount > 0 else { return }
        payments.removeAll { $0.addedBy != nil }
        persist(syncShared: false)
    }
}
