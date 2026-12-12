import Foundation

extension MoneyStore {
    // MARK: Cards

    var activeCards: [Card] { cards.filter(\.isActive) }
    var archivedCards: [Card] { cards.filter { !$0.isActive } }

    func canArchiveCard(id: Card.ID) -> Bool {
        activeCards.count > 1 && activeCards.contains { $0.id == id }
    }

    /// Retires an account without deleting its historical transactions, balances, or analytics.
    /// Durably committed with full rollback if persistence fails.
    @discardableResult
    func archiveCard(id: Card.ID) -> Bool {
        guard !isWriteBlocked, !sharing.isActive,
              canArchiveCard(id: id),
              let index = cards.firstIndex(where: { $0.id == id }) else { return false }
        let priorCards = cards
        let priorDefaultCardID = defaultCardID
        let priorIncomes = recurringIncomes
        let priorPlan = plan
        let priorBills = bills

        cards[index].isArchived = true
        if defaultCardID == id { defaultCardID = nil }
        for i in recurringIncomes.indices where recurringIncomes[i].cardID == id {
            recurringIncomes[i].isActive = false
        }
        refreshOpeningCash()
        clampSetAsideToAvailable()
        if writer == nil { persist(); return true }
        do {
            try commitDurably()
            return true
        } catch {
            cards = priorCards
            defaultCardID = priorDefaultCardID
            recurringIncomes = priorIncomes
            plan = priorPlan
            bills = priorBills
            return false
        }
    }

    /// Restores an archived account back to active selection.
    /// Durably committed with full rollback if persistence fails.
    @discardableResult
    func restoreCard(id: Card.ID) -> Bool {
        guard !isWriteBlocked, !sharing.isActive,
              let index = cards.firstIndex(where: { $0.id == id }),
              !cards[index].isActive else { return false }
        let priorCards = cards
        let priorPlan = plan
        let priorBills = bills

        cards[index].isArchived = nil
        refreshOpeningCash()
        clampSetAsideToAvailable()
        if writer == nil { persist(); return true }
        do {
            try commitDurably()
            return true
        } catch {
            cards = priorCards
            plan = priorPlan
            bills = priorBills
            return false
        }
    }

    func hasLinkedSavingsGoal(cardID: Card.ID) -> Bool {
        savingsGoals.contains { $0.cardID == cardID }
    }

    /// Until card types exist, a negative tracked account is the payoff candidate.
    var creditCardPayoffPreset: (source: Card, destination: Card)? {
        guard let destination = activeCards.first(where: { !$0.isSpendable && balance(of: $0).isNegative }),
              let source = activeCards.first(where: { $0.isSpendable && $0.id != destination.id }) else { return nil }
        return (source, destination)
    }

    /// User-initiated mutation boundary. Check the actual card identity, not UI mode.
    /// The entitlement lookup is performed immediately before mutation, with no
    /// suspension after the final count/identity check.
    func saveCardWithEntitlement(
        _ card: Card,
        lookup: @MainActor () async -> Bool = { await PurchaseManager.hasActiveProEntitlement() }
    ) async throws {
        guard !isWriteBlocked else { throw CocoaError(.fileWriteUnknown) }
        if !cards.contains(where: { $0.id == card.id }), cards.count >= 2 {
            try await PurchaseManager.requireActivePro(lookup: lookup)
        }
        try Task.checkCancellation()
        guard !isWriteBlocked else { throw CocoaError(.fileWriteUnknown) }
        guard upsertCard(card) else { throw CocoaError(.validationMissingMandatoryProperty) }
    }

    func canChangeCurrency(of card: Card) -> Bool {
        card.openingBalance == 0 && (card.balanceAdjustments ?? []).isEmpty
            && !hasLinkedSavingsGoal(cardID: card.id)
            && !recurringIncomes.contains { $0.cardID == card.id }
            && !payments.contains { $0.touchesCard(card.id) }
    }

    /// Internal ledger primitive for trusted setup, recovery and fixtures.
    /// User-created cards must go through saveCardWithEntitlement.
    @discardableResult
    func upsertCard(_ card: Card) -> Bool {
        guard !isWriteBlocked else { return false }
        let priorCards = cards
        let priorPlan = plan
        let priorBills = bills
        if let index = cards.firstIndex(where: { $0.id == card.id }) {
            let existing = cards[index]
            guard existing.currencyCode == card.currencyCode || canChangeCurrency(of: existing) else { return false }
            var updated = card
            updated.balanceAdjustments = existing.balanceAdjustments
            updated.isArchived = existing.isArchived
            cards[index] = updated
        } else {
            cards.append(card)
        }
        refreshOpeningCash()
        clampSetAsideToAvailable()
        if writer == nil { persist(); return true }
        do {
            try commitDurably()
            return true
        } catch {
            cards = priorCards
            plan = priorPlan
            bills = priorBills
            return false
        }
    }

    func canDeleteCard(id: Card.ID) -> Bool {
        guard cards.count > 1, let target = card(id: id) else { return false }
        return !target.isActive || activeCards.count > 1
    }

    /// Deletes a card and its payments. The last active card can't be deleted.
    /// Transfers touching the deleted card preserve the surviving card's leg as a
    /// dated balance adjustment so surviving balances and `plan.limit` stay exact.
    /// Durably committed with full rollback if persistence fails.
    @discardableResult
    func deleteCard(id: Card.ID) -> Bool {
        guard !isWriteBlocked, canDeleteCard(id: id) else { return false }
        let priorCards = cards
        let priorPayments = payments
        let priorCheckItems = checkItems
        let priorDefaultCardID = defaultCardID
        let priorSavingsGoals = savingsGoals
        let priorRecurringIncomes = recurringIncomes
        let priorTripBudgets = tripBudgets
        let priorPlan = plan
        let priorBills = bills

        let removedPayments = payments.filter { $0.touchesCard(id) }
        let removedPaymentIDs = Set(removedPayments.map(\.id))
        let removedAttachments = Set(removedPayments.compactMap(\.attachmentFilename))

        for payment in payments where payment.kind == .move && payment.touchesCard(id) {
            guard let destinationID = payment.destinationCardID,
                  let destinationAmount = payment.destinationAmount else { continue }
            if payment.cardID == id, destinationID != id,
               let survivingIndex = cards.firstIndex(where: { $0.id == destinationID }) {
                let receivedValue = payment.destinationPlanAmount ?? payment.planAmount
                let planDelta: Money? = receivedValue.currencyCode == currencyCode ? receivedValue : toPlanCurrency(destinationAmount)
                var adjustments = cards[survivingIndex].balanceAdjustments ?? []
                adjustments.append(BalanceAdjustment(date: payment.date, delta: destinationAmount, planDelta: planDelta))
                cards[survivingIndex].balanceAdjustments = adjustments
            } else if destinationID == id, payment.cardID != id,
                      let survivingIndex = cards.firstIndex(where: { $0.id == payment.cardID }) {
                let negatedDelta = Money(minorUnits: 0.subtractingClamped(payment.amount.minorUnits), currencyCode: payment.amount.currencyCode)
                let planSource: Money? = payment.planAmount.currencyCode == currencyCode ? payment.planAmount : toPlanCurrency(payment.amount)
                let negatedPlanDelta = planSource.map { Money(minorUnits: 0.subtractingClamped($0.minorUnits), currencyCode: $0.currencyCode) }
                var adjustments = cards[survivingIndex].balanceAdjustments ?? []
                adjustments.append(BalanceAdjustment(date: payment.date, delta: negatedDelta, planDelta: negatedPlanDelta))
                cards[survivingIndex].balanceAdjustments = adjustments
            }
        }
        cards.removeAll { $0.id == id }
        // Not `delete`: that reopens the bill a payment settled. The bills were
        // paid, whatever happens to the card they were paid from.
        payments.removeAll { $0.touchesCard(id) }
        checkItems.removeAll { $0.suggestedCardID == id }
        removeSavingsGoals(forCardID: id)
        recurringIncomes.removeAll { $0.cardID == id }
        pruneTripBudgetPayments(removedPaymentIDs)
        if defaultCardID == id { defaultCardID = nil }
        refreshOpeningCash()
        clampSetAsideToAvailable()

        let survivingAttachments = Set(payments.compactMap(\.attachmentFilename))
        let attachmentsToDelete = removedAttachments.subtracting(survivingAttachments)

        if writer == nil {
            if lastChange?.payment.touchesCard(id) == true { clearUndo() }
            persist()
            for filename in attachmentsToDelete { AttachmentStore.delete(filename: filename, in: receiptDirectory) }
            return true
        }
        do {
            try commitDurably()
            if lastChange?.payment.touchesCard(id) == true { clearUndo() }
            for filename in attachmentsToDelete { AttachmentStore.delete(filename: filename, in: receiptDirectory) }
            return true
        } catch {
            cards = priorCards
            payments = priorPayments
            checkItems = priorCheckItems
            defaultCardID = priorDefaultCardID
            restoreSavingsGoals(priorSavingsGoals)
            recurringIncomes = priorRecurringIncomes
            restoreTripBudgets(priorTripBudgets)
            plan = priorPlan
            bills = priorBills
            return false
        }
    }

    func setSpendable(_ isSpendable: Bool, forCardID id: Card.ID) {
        guard !isWriteBlocked else { return }
        guard let index = cards.firstIndex(where: { $0.id == id }) else { return }
        guard cards[index].isSpendable != isSpendable else { return }
        if isSpendable, hasLinkedSavingsGoal(cardID: id) { return }
        cards[index].isSpendable = isSpendable
        refreshOpeningCash()
        clampSetAsideToAvailable()
        persist()
    }

    /// Correct the ledger at the current instant without changing opening balances.
    @discardableResult
    func setBankBalance(cardID: Card.ID, balance target: Money) -> Bool {
        reconcileAccount(cardID: cardID, actualBalance: target, note: nil)
    }

    /// Build the same ledger for the confirmation and the write. No persistence or notifications here.
    private func correction(cardID: Card.ID, target: Money, note: String?, expectedRecorded: Money?)
        -> (index: Int, card: Card, plan: SpendingPlan, bills: [Bill])? {
        guard !isWriteBlocked, !sharing.isActive, let index = cards.firstIndex(where: { $0.id == cardID }),
              cards[index].isActive,
              cards[index].currencyCode == target.currencyCode else { return nil }
        let current = balance(of: cards[index])
        // A widget or a day rollover can change the ledger while the sheet is open.
        if let expectedRecorded, current != expectedRecorded { return nil }
        let (delta, overflow) = target.minorUnits.subtractingReportingOverflow(current.minorUnits)
        guard !overflow else { return nil }
        guard delta != 0 else { return (index, cards[index], plan, bills) }
        let money = Money(minorUnits: delta, currencyCode: target.currencyCode)
        let valuation = toPlanCurrency(money)
        // Do not accept a spendable correction whose budget effect cannot be valued.
        guard !cards[index].isSpendable || valuation != nil else { return nil }
        let cleanedNote = note?.trimmingCharacters(in: .whitespacesAndNewlines)
        let adjustment = BalanceAdjustment(
            date: now,
            delta: money,
            planDelta: valuation,
            recordedBalance: current,
            actualBalance: target,
            note: (cleanedNote?.isEmpty == false) ? cleanedNote : nil
        )
        var corrections = cards[index].balanceAdjustments ?? []
        corrections.append(adjustment)
        var updated = cards[index]
        updated.balanceAdjustments = corrections
        guard balance(of: updated) == target else { return nil }
        var projected = plan
        var accounts = cards
        accounts[index] = updated
        if let limit = CycleRoller.limit(for: plan, payments: payments, cards: accounts, incomeBefore: effectiveDateCutoff) {
            projected.limit = limit
        } else if updated.isSpendable, let valuation {
            projected.limit = Money(minorUnits: max(0, plan.limit.minorUnits.addingClamped(valuation.minorUnits)), currencyCode: currencyCode)
        }
        let expanded = CycleRoller.materialize(bills, before: plan.end, calendar: calendar)
        if let reserve = projected.setAside {
            let cap = reserveCap(plan: projected, payments: payments, bills: expanded, rates: rates)
            let amount = min(reserve, cap)
            projected.setAside = amount == 0 ? nil : amount
        }
        return (index, updated, projected, expanded)
    }

    func reconciliationPreview(cardID: Card.ID, target: Money, baseline: Money) -> DailyAllowance? {
        guard let next = correction(cardID: cardID, target: target, note: nil, expectedRecorded: baseline) else { return nil }
        return AllowanceCalculator.compute(plan: next.plan, payments: payments, bills: next.bills, now: now, calendar: calendar, rates: rates)
    }

    /// Dated account reconciliation against an actual bank balance, outside income/expense totals.
    @discardableResult
    func reconcileAccount(cardID: Card.ID, actualBalance target: Money, note: String? = nil, expectedRecorded: Money? = nil) -> Bool {
        refreshTransactionClock()
        guard let next = correction(cardID: cardID, target: target, note: note, expectedRecorded: expectedRecorded) else { return false }
        guard next.card != cards[next.index] else { return true }
        let priorCards = cards
        let priorPlan = plan
        let priorBills = bills
        cards[next.index] = next.card
        plan = next.plan
        bills = next.bills
        if writer == nil {
            persist()
            return true
        }
        do {
            try commitDurably()
            return true
        } catch {
            cards = priorCards
            plan = priorPlan
            bills = priorBills
            return false
        }
    }

    // MARK: Debts and your total

    func upsertDebt(_ debt: Debt) {
        guard !isWriteBlocked else { return }
        if let index = debts.firstIndex(where: { $0.id == debt.id }) {
            debts[index] = debt
        } else {
            debts.append(debt)
        }
        persist()
    }

    func settle(_ debt: Debt) {
        refreshTransactionClock()
        guard !isWriteBlocked else { return }
        guard let index = debts.firstIndex(where: { $0.id == debt.id }) else { return }
        debts[index].settledOn = now
        persist()
    }

    func reopen(_ debt: Debt) {
        guard !isWriteBlocked else { return }
        guard let index = debts.firstIndex(where: { $0.id == debt.id }) else { return }
        debts[index].settledOn = nil
        persist()
    }

    func deleteDebt(_ debt: Debt) {
        guard !isWriteBlocked else { return }
        debts.removeAll { $0.id == debt.id }
        persist()
    }

    func upsertThing(_ thing: OwnedThing) {
        guard !isWriteBlocked else { return }
        if let index = things.firstIndex(where: { $0.id == thing.id }) {
            things[index] = thing
        } else {
            things.append(thing)
        }
        persist()
    }

    func deleteThing(_ thing: OwnedThing) {
        guard !isWriteBlocked else { return }
        things.removeAll { $0.id == thing.id }
        persist()
    }

    func openDebtsTotal(_ direction: Debt.Direction) -> Money {
        let total = debts
            .filter { $0.isOpen && $0.direction == direction }
            .reduce(0) { $0.addingClamped(toPlanCurrency($1.amount)?.minorUnits ?? 0) }
        return Money(minorUnits: total, currencyCode: currencyCode)
    }

    var netWorth: NetWorth {
        NetWorth.compute(cardBalances: cards.map(balance(of:)), things: things, debts: debts, currencyCode: currencyCode) { money in
            rates?.convert(money, to: currencyCode)
        }
    }
}
