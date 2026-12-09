import Foundation

extension MoneyStore {
    /// Bulk category reassignment for eligible payments.
    /// Skips transfers (`.move`), shared-plan records from others, and mismatched income/expense directions.
    @discardableResult
    func bulkReassignCategory(paymentIDs: Set<Payment.ID>, to category: SpendCategory) -> Int {
        guard !isWriteBlocked, !paymentIDs.isEmpty else { return 0 }
        let isIncomeCategory = categories(isIncome: true).contains(category)
        let isExpenseCategory = categories(isIncome: false).contains(category)
        guard isIncomeCategory || isExpenseCategory else { return 0 }

        let prior = payments
        var changed = 0
        for i in payments.indices where paymentIDs.contains(payments[i].id) {
            let p = payments[i]
            guard p.kind != .move, p.addedBy == nil else { continue }
            if p.kind == .moneyIn && !isIncomeCategory { continue }
            if p.kind == .moneyOut && !isExpenseCategory { continue }
            if payments[i].category != category {
                payments[i].category = category
                changed += 1
            }
        }
        guard changed > 0 else { return 0 }
        if writer == nil { persist(); return changed }
        do {
            syncDerivedLimit()
            try writer?.write(snapshot, sequence: 0)
            publishWidgetSnapshot()
            return changed
        } catch {
            payments = prior
            persist(syncShared: false)
            return 0
        }
    }

    /// Bulk account reassignment when financially valid:
    /// target card must be active and match each payment's currency (no invalid cross-currency reassignment).
    /// Skips transfers (`.move`) and shared-plan records from others.
    @discardableResult
    func bulkReassignCard(paymentIDs: Set<Payment.ID>, to cardID: Card.ID) -> Int {
        guard !isWriteBlocked, !paymentIDs.isEmpty,
              let target = card(id: cardID), target.isActive else { return 0 }

        let prior = payments
        var changed = 0
        for i in payments.indices where paymentIDs.contains(payments[i].id) {
            let p = payments[i]
            guard p.kind != .move, p.addedBy == nil,
                  p.amount.currencyCode == target.currencyCode,
                  p.cardID != target.id else { continue }
            payments[i].cardID = target.id
            changed += 1
        }
        guard changed > 0 else { return 0 }
        refreshOpeningCash()
        clampSetAsideToAvailable()
        if writer == nil { persist(); return changed }
        do {
            syncDerivedLimit()
            try writer?.write(snapshot, sequence: 0)
            publishWidgetSnapshot()
            return changed
        } catch {
            payments = prior
            refreshOpeningCash()
            clampSetAsideToAvailable()
            persist(syncShared: false)
            return 0
        }
    }

    /// Bulk deletion with bill reopening, attachment cleanup, and atomic rollback on failure.
    @discardableResult
    func bulkDeletePayments(paymentIDs: Set<Payment.ID>) -> Int {
        guard !isWriteBlocked, !paymentIDs.isEmpty else { return 0 }
        let targets = payments.filter { paymentIDs.contains($0.id) && $0.addedBy == nil }
        guard !targets.isEmpty else { return 0 }

        let targetIDs = Set(targets.map(\.id))
        let priorPayments = payments
        let priorBills = bills
        let priorPlan = plan

        // Reopen bills settled by deleted payments.
        for target in targets {
            if let billID = target.billID, let billIndex = bills.firstIndex(where: { $0.id == billID }) {
                bills[billIndex].paidOn = nil
            }
        }
        payments.removeAll { targetIDs.contains($0.id) }
        if let lastID = lastChange?.payment.id, targetIDs.contains(lastID) {
            clearUndo()
        }
        refreshOpeningCash()
        clampSetAsideToAvailable()

        if writer == nil {
            for target in targets {
                if let file = target.attachmentFilename { AttachmentStore.delete(filename: file) }
            }
            persist()
            return targets.count
        }
        do {
            syncDerivedLimit()
            try writer?.write(snapshot, sequence: 0)
            for target in targets {
                if let file = target.attachmentFilename { AttachmentStore.delete(filename: file) }
            }
            publishWidgetSnapshot()
            return targets.count
        } catch {
            payments = priorPayments
            bills = priorBills
            plan = priorPlan
            persist(syncShared: false)
            return 0
        }
    }
}
