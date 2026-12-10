import Foundation

struct BulkEditOutcome: Equatable, Sendable {
    let updated: Int
    let skipped: Int
    let failed: Bool

    static let empty = BulkEditOutcome(updated: 0, skipped: 0, failed: false)
}

extension MoneyStore {
    /// Bulk category reassignment for eligible payments.
    /// Skips transfers (`.move`), shared-plan records from others, and mismatched income/expense directions.
    /// Atomically restores full state (`payments`, `plan`) if durable commit fails.
    @discardableResult
    func bulkReassignCategory(paymentIDs: Set<Payment.ID>, to category: SpendCategory) -> Int {
        bulkReassignCategoryDetailed(paymentIDs: paymentIDs, to: category).updated
    }

    func bulkReassignCategoryDetailed(paymentIDs: Set<Payment.ID>, to category: SpendCategory) -> BulkEditOutcome {
        guard !isWriteBlocked, !paymentIDs.isEmpty else { return .empty }
        let isIncomeCategory = categories(isIncome: true).contains(category)
        let isExpenseCategory = categories(isIncome: false).contains(category)
        guard isIncomeCategory || isExpenseCategory else { return .empty }

        let priorPayments = payments
        let priorPlan = plan
        let priorBills = bills
        var changed = 0
        var skipped = 0
        for i in payments.indices where paymentIDs.contains(payments[i].id) {
            let p = payments[i]
            if p.kind == .move || p.addedBy != nil || (p.kind == .moneyIn && !isIncomeCategory) || (p.kind == .moneyOut && !isExpenseCategory) {
                skipped += 1
                continue
            }
            if payments[i].category != category {
                payments[i].category = category
                changed += 1
            }
        }
        guard changed > 0 else { return BulkEditOutcome(updated: 0, skipped: skipped, failed: false) }
        if writer == nil { persist(); return BulkEditOutcome(updated: changed, skipped: skipped, failed: false) }
        do {
            try commitDurably()
            return BulkEditOutcome(updated: changed, skipped: skipped, failed: false)
        } catch {
            payments = priorPayments
            plan = priorPlan
            bills = priorBills
            return BulkEditOutcome(updated: 0, skipped: skipped, failed: true)
        }
    }

    /// Bulk account reassignment when financially valid:
    /// target card must be active and match each payment's currency (no invalid cross-currency reassignment).
    /// Skips transfers (`.move`) and shared-plan records from others.
    /// Atomically restores full state (`payments`, `plan`, `setAside`, `cycleOpeningCash`) on failure.
    @discardableResult
    func bulkReassignCard(paymentIDs: Set<Payment.ID>, to cardID: Card.ID) -> Int {
        bulkReassignCardDetailed(paymentIDs: paymentIDs, to: cardID).updated
    }

    func bulkReassignCardDetailed(paymentIDs: Set<Payment.ID>, to cardID: Card.ID) -> BulkEditOutcome {
        guard !isWriteBlocked, !paymentIDs.isEmpty,
              let target = card(id: cardID), target.isActive else { return .empty }

        let priorPayments = payments
        let priorPlan = plan
        let priorBills = bills
        var changed = 0
        var skipped = 0
        for i in payments.indices where paymentIDs.contains(payments[i].id) {
            let p = payments[i]
            if p.kind == .move || p.addedBy != nil || p.amount.currencyCode != target.currencyCode {
                skipped += 1
                continue
            }
            if p.cardID != target.id {
                payments[i].cardID = target.id
                changed += 1
            }
        }
        guard changed > 0 else { return BulkEditOutcome(updated: 0, skipped: skipped, failed: false) }
        refreshOpeningCash()
        clampSetAsideToAvailable()
        if writer == nil { persist(); return BulkEditOutcome(updated: changed, skipped: skipped, failed: false) }
        do {
            try commitDurably()
            return BulkEditOutcome(updated: changed, skipped: skipped, failed: false)
        } catch {
            payments = priorPayments
            plan = priorPlan
            bills = priorBills
            return BulkEditOutcome(updated: 0, skipped: skipped, failed: true)
        }
    }

    /// Bulk deletion with bill reopening, attachment cleanup, and full atomic rollback on failure.
    @discardableResult
    func bulkDeletePayments(paymentIDs: Set<Payment.ID>) -> Int {
        bulkDeletePaymentsDetailed(paymentIDs: paymentIDs).updated
    }

    func bulkDeletePaymentsDetailed(paymentIDs: Set<Payment.ID>) -> BulkEditOutcome {
        guard !isWriteBlocked, !paymentIDs.isEmpty else { return .empty }
        let selected = payments.filter { paymentIDs.contains($0.id) }
        let targets = selected.filter { $0.addedBy == nil }
        let skipped = selected.count - targets.count
        guard !targets.isEmpty else { return BulkEditOutcome(updated: 0, skipped: skipped, failed: false) }

        let targetIDs = Set(targets.map(\.id))
        let priorPayments = payments
        let priorBills = bills
        let priorPlan = plan
        let priorTripBudgets = tripBudgets

        for target in targets {
            if let billID = target.billID,
               let billIndex = bills.firstIndex(where: { $0.id == billID && $0.paidOn == target.date }) {
                bills[billIndex].paidOn = nil
            }
        }
        payments.removeAll { targetIDs.contains($0.id) }
        pruneTripBudgetPayments(targetIDs)
        refreshOpeningCash()
        clampSetAsideToAvailable()

        if writer == nil {
            if let lastID = lastChange?.payment.id, targetIDs.contains(lastID) {
                clearUndo()
            }
            for target in targets {
                if let file = target.attachmentFilename { AttachmentStore.delete(filename: file) }
            }
            persist()
            return BulkEditOutcome(updated: targets.count, skipped: skipped, failed: false)
        }
        do {
            try commitDurably()
            if let lastID = lastChange?.payment.id, targetIDs.contains(lastID) {
                clearUndo()
            }
            for target in targets {
                if let file = target.attachmentFilename { AttachmentStore.delete(filename: file) }
            }
            return BulkEditOutcome(updated: targets.count, skipped: skipped, failed: false)
        } catch {
            payments = priorPayments
            bills = priorBills
            plan = priorPlan
            restoreTripBudgets(priorTripBudgets)
            return BulkEditOutcome(updated: 0, skipped: skipped, failed: true)
        }
    }
}
