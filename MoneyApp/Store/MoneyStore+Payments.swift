import Foundation

extension MoneyStore {
    // MARK: Payments

    /// Inserts a new payment or replaces the one with the same id.
    /// `isQuickLog`: a one-tap log from Today, offered back as "Logged …" for
    /// `Metrics.quickLogUndoWindow` instead of the usual "Saved …".
    @discardableResult
    func save(_ payment: Payment, isQuickLog: Bool = false) -> Bool {
        refreshTransactionClock()
        saveProblem = isWriteBlocked ? .unavailable : .cardOrCurrency
        guard var payment = validatedPayment(payment) else { return false }
        let existingIndex = payments.firstIndex { $0.id == payment.id }
        let old = existingIndex.map { payments[$0] }
        let attachmentChanged = old?.attachmentFilename != payment.attachmentFilename
        let prior = attachmentChanged && writer != nil ? snapshot : nil
        if let old {
            if old.addedBy != nil { saveProblem = .addedBySomeoneElse; return false }
            if (old.kind == .move) != (payment.kind == .move) { saveProblem = .changesKind; return false }
            if payment.cardID != old.cardID, card(id: payment.cardID)?.isActive != true {
                post(.paymentNeedsMatchingCard)
                return false
            }
            if payment.kind == .move, payment.destinationCardID != old.destinationCardID,
               payment.destinationCardID.flatMap({ card(id: $0)?.isActive }) != true {
                post(.paymentNeedsMatchingCard)
                return false
            }
        } else {
            guard card(id: payment.cardID)?.isActive == true else {
                post(.paymentNeedsMatchingCard)
                return false
            }
            if payment.kind == .move, payment.destinationCardID.flatMap({ card(id: $0)?.isActive }) != true {
                post(.paymentNeedsMatchingCard)
                return false
            }
        }
        // A linked payment settles a specific obligation. A generic edit
        // must not change its amount, direction or identity behind that bill.
        if let old, old.billID != payment.billID { saveProblem = .settlesBill; return false }
        if let billID = payment.billID {
            guard payment.kind == .moneyOut else { saveProblem = .settlesBill; return false }
            if old == nil {
                guard let index = bills.firstIndex(where: { $0.id == billID }), matchingBills(for: payment).contains(where: { $0.id == billID }) else { saveProblem = .settlesBill; return false }
                bills[index].paidOn = payment.date
            }
            if let old {
            // Only the payment that marks the bill paid is tied to it. One from a
            // cycle that closed before occurrences existed edits like any other.
            if let billIndex = bills.firstIndex(where: { $0.id == billID && $0.paidOn == old.date }) {
                guard payment.amount == old.amount else { saveProblem = .settlesBill; return false }
                guard payment.date == old.date || payment.date <= now else { saveProblem = .billPaidInFuture; return false }
                bills[billIndex].paidOn = payment.date
            }
            }
        }
        if let old, old.amount.currencyCode == payment.amount.currencyCode, old.planAmount.currencyCode == currencyCode, old.date == payment.date {
            payment.planRate = old.planRate
            payment.addedBy = old.addedBy
        }
        if payment.kind == .move {
            guard let valued = valuedTransfer(payment, previous: old) else {
                saveProblem = .needsRate
                post(.paymentNeedsMatchingCard)
                return false
            }
            payment = valued
        } else {
            payment = withPlanAmount(payment)
        }
        if let existingIndex {
            payments[existingIndex] = payment
            if !payment.isSpending { pruneTripBudgetPayments([payment.id]) }
        } else {
            payments.append(payment)
        }
        if payment.date < plan.start || (old.map { $0.date < plan.start } ?? false) {
            refreshOpeningCash()
            clampSetAsideToAvailable()
        }
        if let prior {
            do {
                try commitPaymentChanges(restoring: prior)
            } catch {
                saveProblem = .unavailable
                return false
            }
            if let filename = old?.attachmentFilename,
               !payments.contains(where: { $0.attachmentFilename == filename }) {
                AttachmentStore.delete(filename: filename, in: receiptDirectory)
            }
        } else {
            persist()
        }
        if old == nil {
            if isQuickLog {
                offerUndo(.quickLogged(payment), window: Metrics.quickLogUndoWindow)
            } else {
                offerUndo(.saved(payment))
            }
        } else if lastChange?.payment.id == payment.id {
            clearUndo()
        }
        saveProblem = nil
        return true
    }

    /// Exact amount and currency, unpaid occurrence in this cycle (including overdue).
    func matchingBills(for payment: Payment) -> [Bill] {
        guard payment.kind == .moneyOut, plan.contains(payment.date), payment.date <= now else { return [] }
        return bills.filter { !$0.isPaid && $0.dueDate < plan.end && $0.amount == payment.amount }
            .sorted { $0.dueDate < $1.dueDate }
    }

    @discardableResult
    func saveMatchingBill(_ payment: Payment, billID: Bill.ID) -> Bool {
        guard !payments.contains(where: { $0.id == payment.id }) else { return false }
        var linked = payment
        linked.billID = billID
        return save(linked)
    }

    var paydayIncomeSuggestion: Money? {
        guard paydayIncomeCard != nil else { return nil }
        return plan.pendingPaydayIncome
    }

    var paydayIncomeCard: Card? {
        guard !isWriteBlocked, !sharing.isActive, plan.contains(now),
              let pending = plan.pendingPaydayIncome, pending.currencyCode == currencyCode,
              let previous = archivedCycles.last, previous.end == plan.start, previous.start < previous.end else { return nil }
        let (cards, payments) = (self.cards, self.payments)
        if let cached = paySourceCache, cached.payments == paymentsRevision,
           cached.cards == cardsRevision, cached.plan == planRevision, cached.archive == archivedCyclesRevision {
            return cached.id.flatMap { card(id: $0) }
        }
        // Revalidate legacy prompts and edits. Even a scheduled pay entry
        // for the current period must not be duplicated by a one-tap repeat.
        let pay = CycleRoller.singlePay(in: previous.start..<previous.end, currency: currencyCode,
                                         cards: cards, payments: payments)
        let hasPay = payments.contains { $0.kind == .moneyIn && $0.category == .income && plan.contains($0.date) }
        let id = !hasPay && pay?.amount == pending ? pay?.cardID : nil
        paySourceCache = (paymentsRevision, cardsRevision, planRevision, archivedCyclesRevision, id)
        return id.flatMap { card(id: $0) }
    }

    func dismissPaydayIncomeSuggestion() {
        guard plan.pendingPaydayIncome != nil, !isWriteBlocked else { return }
        plan.pendingPaydayIncome = nil
        persist()
    }

    @discardableResult
    func logPaydayIncome(cardID: Card.ID, amount: Money) -> Bool {
        refreshTransactionClock()
        guard paydayIncomeSuggestion == amount, paydayIncomeCard?.id == cardID, amount.minorUnits > 0,
              let card = card(id: cardID), card.isActive, card.isSpendable, card.currencyCode == amount.currencyCode else { return false }
        guard save(Payment(kind: .moneyIn, amount: amount, category: .income, cardID: cardID, note: AppLanguage.localized("Payday"), date: now)) else { return false }
        dismissPaydayIncomeSuggestion()
        return true
    }

    /// Reject invalid local payment references rather than corrupt card balances.
    ///
    /// The card must exist and must be denominated in the payment's currency.
    /// A euro purchase on a sterling card debits sterling at the bank's rate,
    /// not euros, so recording EUR against that card would make its balance
    /// describe money the account never held.
    ///
    /// Cross-currency is still supported, and this is what supports it: a card
    /// may be denominated in any currency, and `withPlanAmount` converts its
    /// payments into the plan's currency, holding `planRate` so the figure
    /// stays fixed at what it was worth on the day.
    func validatedPayment(_ payment: Payment) -> Payment? {
        guard !isWriteBlocked, payment.amount.minorUnits > 0,
              let card = card(id: payment.cardID), card.currencyCode == payment.amount.currencyCode else {
            post(.paymentNeedsMatchingCard)
            return nil
        }
        if payment.kind == .move {
            // Both actual account amounts must be present. Equal-currency moves
            // must conserve their units; fees are separate expense records.
            guard payment.billID == nil, payment.addedBy == nil,
                  let destinationID = payment.destinationCardID, destinationID != card.id,
                  let destination = self.card(id: destinationID),
                  let credited = payment.destinationAmount,
                  credited.minorUnits > 0, destination.currencyCode == credited.currencyCode,
                  credited.currencyCode != payment.amount.currencyCode || credited == payment.amount
            else { post(.paymentNeedsMatchingCard); return nil }
        } else if payment.destinationCardID != nil || payment.destinationAmount != nil {
            post(.paymentNeedsMatchingCard)
            return nil
        }
        return payment
    }

    /// Freeze both valuations at entry. If one leg is in the plan currency,
    /// the actual exchange defines the other leg's value; otherwise a usable
    /// reference rate is needed. A note-only edit needs no live FX lookup.
    private func valuedTransfer(_ transfer: Payment, previous: Payment?) -> Payment? {
        guard let received = transfer.destinationAmount else { return nil }
        var result = transfer
        let sent = transfer.amount
        if let previous, previous.date == transfer.date,
           previous.amount == sent, previous.destinationAmount == received,
           previous.planAmount.currencyCode == currencyCode,
           let priorDestination = previous.destinationPlanAmount, priorDestination.currencyCode == currencyCode {
            result.planAmount = previous.planAmount
            result.planRate = previous.planRate
            result.destinationPlanAmount = priorDestination
            result.destinationPlanRate = previous.destinationPlanRate
            return result
        }
        let value: Money
        if sent.currencyCode == currencyCode { value = sent }
        else if received.currencyCode == currencyCode { value = received }
        else {
            let historicalRate = previous.flatMap { old in
                old.date == transfer.date && old.amount.currencyCode == sent.currencyCode && old.planAmount.currencyCode == currencyCode ? old.planRate : nil
            }
            guard let rate = historicalRate ?? rates?.rate(from: sent.currencyCode, to: currencyCode),
                  let converted = Money.checked(major: sent.decimalValue * rate, currencyCode: currencyCode),
                  converted.minorUnits > 0 else { return nil }
            value = converted
        }
        result.planAmount = value
        result.destinationPlanAmount = value
        result.planRate = sent.currencyCode == currencyCode ? nil : value.decimalValue / sent.decimalValue
        result.destinationPlanRate = received.currencyCode == currencyCode ? nil : value.decimalValue / received.decimalValue
        return result
    }

    /// Single source of truth for payment deletion permission across Today, History, and bulk actions.
    func canDeletePayment(_ payment: Payment) -> Bool {
        !isWriteBlocked && payment.addedBy == nil
    }

    /// Removes a payment. Offers Undo unless the delete is itself an undo.
    func delete(_ payment: Payment, offersUndo: Bool = true) {
        guard let payment = payments.first(where: { $0.id == payment.id }), canDeletePayment(payment) else { return }
        let prior = payment.attachmentFilename != nil && writer != nil ? snapshot : nil
        var place = UndoableChange.Place(of: payment.id, in: payments)
        place.tripIDs = Set(tripBudgets.filter { $0.paymentIDs.contains(payment.id) }.map(\.id))
        pruneTripBudgetPayments([payment.id])
        payments.removeAll { $0.id == payment.id }
        var billPaidOn: Date?
        if let billID = payment.billID, let index = bills.firstIndex(where: { $0.id == billID && $0.paidOn == payment.date }) {
            billPaidOn = bills[index].paidOn
            bills[index].paidOn = nil
        }
        if payment.date < plan.start {
            refreshOpeningCash()
            clampSetAsideToAvailable()
        }
        if let prior {
            do { try commitPaymentChanges(restoring: prior) } catch { return }
        } else {
            persist()
        }
        if offersUndo {
            offerUndo(.deleted(payment, billPaidOn: billPaidOn, place: place))
        } else if let filename = payment.attachmentFilename, writer != nil,
                  !payments.contains(where: { $0.attachmentFilename == filename }) {
            AttachmentStore.delete(filename: filename, in: receiptDirectory)
        }
    }

    /// Swipe right in History: copy a payment to now.
    func duplicate(_ payment: Payment) {
        refreshTransactionClock()
        let copy = Payment(
            kind: payment.kind,
            amount: payment.amount,
            planAmount: payment.planAmount,
            category: payment.category,
            cardID: payment.cardID,
            note: payment.note,
            date: now,
            destinationCardID: payment.destinationCardID,
            destinationAmount: payment.destinationAmount
        )
        save(copy)
    }

    /// Reverses the last save or delete: from the tab bar's Undo, or a shake.
    func undoLastChange() {
        guard !isWriteBlocked, let change = lastChange else { return }
        clearUndo()
        switch change {
        case .saved(let payment), .quickLogged(let payment):
            delete(payment, offersUndo: false)
        case .deleted(let payment, let billPaidOn, let place):
            let legacyMove = payment.kind == .move && payment.destinationCardID == nil && payment.destinationAmount == nil
            guard !isWriteBlocked, (legacyMove ? card(id: payment.cardID)?.currencyCode == payment.amount.currencyCode : validatedPayment(payment) != nil), !payments.contains(where: { $0.id == payment.id }) else { return }
            if let billID = payment.billID, billPaidOn != nil {
                guard bills.contains(where: { $0.id == billID && !$0.isPaid }),
                      !payments.contains(where: { $0.billID == billID }) else { return }
            }
            payments.insert(payment, at: place.index(in: payments))
            restoreTripMembership(payment.id, in: place.tripIDs)
            if let billPaidOn, let billID = payment.billID, let index = bills.firstIndex(where: { $0.id == billID && $0.paidOn == nil }) {
                bills[index].paidOn = billPaidOn
            }
            if payment.date < plan.start {
                refreshOpeningCash()
            }
            persist()
        }
    }

    /// "Mark paid": records the bill's payment and marks it paid today.
    /// Plan's split: put money aside before payday. Clamped to what's free; 0 clears it.
    func setAside(_ minorUnits: Int) {
        guard !isWriteBlocked else { return }
        let value = min(max(0, minorUnits), maxSetAside)
        plan.setAside = value == 0 ? nil : value
        persist()
    }

    /// One − / + step on Put aside, from the amount saved now rather than one a view
    /// read earlier: a held button repeats faster than the view redraws, and each
    /// repeat has to build on the last.
    func stepSetAside(by delta: Int) {
        setAside(PlanSetAsideStepper.stepped(plan.setAside ?? 0, by: delta, max: maxSetAside))
    }

    /// The occurrence kept beyond payday is shown, but belongs to the next cycle.
    func canMarkPaid(_ bill: Bill) -> Bool {
        !bill.isPaid && bill.dueDate < plan.end
    }

    @discardableResult
    func markPaid(_ bill: Bill) -> Bool {
        refreshTransactionClock()
        guard !isWriteBlocked else { return false }
        guard let index = bills.firstIndex(where: { $0.id == bill.id }), !bills[index].isPaid, bills[index].dueDate < plan.end else { return false }
        let current = bills[index]
        let matchingDefault = defaultCard.flatMap { $0.currencyCode == current.amount.currencyCode ? $0 : nil }
        guard let cardID = (
            matchingDefault
            ?? activeCards.first(where: { $0.isSpendable && $0.currencyCode == current.amount.currencyCode })
            ?? activeCards.first(where: { $0.currencyCode == current.amount.currencyCode })
        )?.id else { post(.paymentNeedsMatchingCard); return false }
        let payment = Payment(amount: current.amount, category: current.category ?? .bills, cardID: cardID, note: current.name, date: now, billID: current.id)
        guard validatedPayment(payment) != nil else { return false }
        bills[index].paidOn = now
        payments.append(withPlanAmount(payment))
        persist()
        return true
    }

    /// "Save all": payments said out loud. Repeating ones also become bills,
    /// next due one period from now.
    @discardableResult
    func saveSpoken(_ items: [SpokenPayment], cardID: Card.ID, persistImmediately: Bool = true) -> Bool {
        refreshTransactionClock()
        // Said out loud, an amount is in the currency of the card it goes on.
        guard !isWriteBlocked, let targetCard = card(id: cardID), targetCard.isActive, !items.isEmpty,
              items.allSatisfy({ $0.minorUnits > 0 && $0.kind != .move }),
              items.allSatisfy({ item in
                  item.repeats == nil || item.kind != .moneyOut || toPlanCurrency(Money(minorUnits: item.minorUnits, currencyCode: targetCard.currencyCode)) != nil
              })
        else { post(.paymentNeedsMatchingCard); return false }
        let code = targetCard.currencyCode
        for item in items {
            let amount = Money(minorUnits: item.minorUnits, currencyCode: code)
            payments.append(withPlanAmount(Payment(kind: item.kind, amount: amount, category: item.category, cardID: cardID, note: item.note, date: now)))
            if let repeats = item.repeats, item.kind == .moneyOut {
                var bill = Bill(name: item.note, amount: amount, dueDate: nextDueDate(after: now, repeats: repeats), repeats: repeats, systemImage: categorySymbol(item.category), category: item.category)
                bill.planValuation = toPlanCurrency(amount)
                bills.append(bill)
            }
        }
        if persistImmediately { persist() }
        return true
    }

    func nextDueDate(after date: Date, repeats: Bill.Repeat) -> Date {
        CycleRoller.nextDueDate(after: date, repeats: repeats, calendar: calendar)
    }

    /// Side-effect-free proposal for immediate Apple Pay confirmation.
    struct ApplePayProposal: Equatable, Sendable {
        let amount: Money
        let merchant: String
        let suggestedCategory: SpendCategory
        let suggestedCardID: Card.ID
        let suggestedCardName: String
        let captureDate: Date
        let isMaybeDuplicate: Bool
        let canConfirmImmediately: Bool
    }

    enum ImmediateApplePayCommitResult: Equatable, Sendable {
        case committed(Payment.ID)
        case alreadyRecorded
        case ineligible
        case writeFailed
    }

    /// Computes a proposed Apple Pay expense without mutating store state.
    func proposeApplePayCapture(
        amount: Money,
        merchant: String,
        at captureDate: Date
    ) -> ApplePayProposal? {
        guard !isWriteBlocked, amount.minorUnits > 0 else { return nil }
        let matchingCurrencyCards = activeCards.filter { $0.currencyCode == amount.currencyCode }
        let matchingDefault = defaultCard.flatMap { $0.currencyCode == amount.currencyCode ? $0 : nil }
        let resolvedCard = matchingDefault
            ?? matchingCurrencyCards.first(where: \.isSpendable)
            ?? matchingCurrencyCards.first
            ?? defaultCard
        guard let card = resolvedCard else { return nil }

        let cleanedMerchant = merchant.trimmingCharacters(in: .whitespacesAndNewlines)
        let category = MerchantRule.match(note: cleanedMerchant, kind: .moneyOut, rules: merchantRules)
            ?? SpokenPaymentParser.guessCategory(for: cleanedMerchant.lowercased())
        let duplicate = checkItems.contains {
            $0.amount == amount && ($0.merchant.caseInsensitiveCompare(cleanedMerchant) == .orderedSame || $0.source == .bankAlert)
                && calendar.isDate($0.date, inSameDayAs: captureDate)
        } || payments.contains {
            $0.amount == amount && $0.note.caseInsensitiveCompare(cleanedMerchant) == .orderedSame
                && calendar.isDate($0.date, inSameDayAs: captureDate)
        }
        let eligibleForImmediate = !sharing.isActive
            && card.isActive
            && card.currencyCode == amount.currencyCode
            && !duplicate

        return ApplePayProposal(
            amount: amount,
            merchant: cleanedMerchant,
            suggestedCategory: category,
            suggestedCardID: card.id,
            suggestedCardName: card.name,
            captureDate: captureDate,
            isMaybeDuplicate: duplicate,
            canConfirmImmediately: eligibleForImmediate
        )
    }

    /// Revalidates everything after an async confirmation prompt and commits exactly one
    /// expense via the existing durable `save(_:)` boundary without leaving a duplicate CheckItem.
    @discardableResult
    func commitImmediateApplePay(proposal: ApplePayProposal) -> ImmediateApplePayCommitResult {
        guard !isWriteBlocked, !sharing.isActive, proposal.amount.minorUnits > 0 else {
            return .ineligible
        }
        guard let account = card(id: proposal.suggestedCardID),
              account.isActive,
              account.currencyCode == proposal.amount.currencyCode else {
            return .ineligible
        }
        let merchant = proposal.merchant.trimmingCharacters(in: .whitespacesAndNewlines)
        let dedupWindow: TimeInterval = 5
        if payments.contains(where: {
            $0.kind == .moneyOut &&
            $0.amount == proposal.amount &&
            $0.cardID == account.id &&
            $0.note.caseInsensitiveCompare(merchant) == .orderedSame &&
            abs(proposal.captureDate.timeIntervalSince($0.date)) <= dedupWindow
        }) {
            return .alreadyRecorded
        }

        let rawPayment = Payment(
            kind: .moneyOut,
            amount: proposal.amount,
            category: proposal.suggestedCategory,
            cardID: account.id,
            note: merchant,
            date: proposal.captureDate
        )
        guard let validated = validatedPayment(rawPayment) else { return .ineligible }

        let priorPayments = payments
        let priorPlan = plan
        let priorBills = bills
        let priorCheckItems = checkItems

        payments.append(validated)
        refreshOpeningCash()
        checkItems.removeAll {
            $0.source == .applePay &&
            $0.amount == proposal.amount &&
            $0.merchant.caseInsensitiveCompare(merchant) == .orderedSame &&
            abs(proposal.captureDate.timeIntervalSince($0.date)) <= dedupWindow
        }

        do {
            try commitDurably()
            publishWidgetSnapshot()
            return .committed(validated.id)
        } catch {
            payments = priorPayments
            plan = priorPlan
            bills = priorBills
            checkItems = priorCheckItems
            return .writeFailed
        }
    }

    /// Siri / Shortcuts: a payment caught from Apple Pay or a bank alert waits in the Check list.
    @discardableResult
    func catchPayment(
        amount: Money,
        merchant: String,
        source: CheckItem.Source = .applePay,
        cardLastFour: String? = nil,
        at captureDate: Date? = nil,
        persistImmediately: Bool = true
    ) -> Bool {
        refreshTransactionClock()
        let eventDate = captureDate ?? now
        guard !isWriteBlocked, amount.minorUnits > 0 else { return false }
        let matchingCurrencyCards = activeCards.filter { $0.currencyCode == amount.currencyCode }
        let lastFourMatches = cardLastFour.map { suffix in
            matchingCurrencyCards.filter { $0.lastFour == suffix }
        } ?? []
        let matchingDefault = defaultCard.flatMap { $0.currencyCode == amount.currencyCode ? $0 : nil }

        let resolvedCard: Card?
        var needsCardSelection = false
        if lastFourMatches.count == 1 {
            resolvedCard = lastFourMatches[0]
        } else if source == .bankAlert {
            if let matchingDefault, matchingCurrencyCards.count == 1 {
                resolvedCard = matchingDefault
            } else if matchingCurrencyCards.count == 1 {
                resolvedCard = matchingCurrencyCards[0]
            } else if let candidate = matchingDefault ?? matchingCurrencyCards.first(where: \.isSpendable) ?? matchingCurrencyCards.first {
                // Multiple accounts share this currency and no unique last-4 matched:
                // require explicit account confirmation instead of silently guessing.
                resolvedCard = candidate
                needsCardSelection = true
            } else {
                resolvedCard = nil
            }
        } else {
            resolvedCard = matchingDefault
                ?? matchingCurrencyCards.first(where: \.isSpendable)
                ?? matchingCurrencyCards.first
                ?? defaultCard
        }
        guard let cardID = resolvedCard?.id else { return false }

        let merchant = merchant.trimmingCharacters(in: .whitespacesAndNewlines)
        // Wallet and Shortcuts automations can deliver the same event twice in quick succession.
        let dedupWindow: TimeInterval = source == .bankAlert ? 120 : 5
        if checkItems.contains(where: {
            $0.source == source && $0.suggestedCardID == cardID &&
            ($0.needsCardSelection == true) == needsCardSelection && $0.amount == amount &&
            $0.merchant.caseInsensitiveCompare(merchant) == .orderedSame &&
            abs(eventDate.timeIntervalSince($0.date)) <= dedupWindow
        }) { return true }
        let category = MerchantRule.match(note: merchant, kind: .moneyOut, rules: merchantRules)
            ?? SpokenPaymentParser.guessCategory(for: merchant.lowercased())
        let duplicate = checkItems.contains {
            $0.amount == amount && ($0.merchant.caseInsensitiveCompare(merchant) == .orderedSame || source == .bankAlert || $0.source == .bankAlert)
                && calendar.isDate($0.date, inSameDayAs: eventDate)
        } || payments.contains {
            $0.amount == amount && ($0.note.caseInsensitiveCompare(merchant) == .orderedSame || source == .bankAlert)
                && calendar.isDate($0.date, inSameDayAs: eventDate)
        }
        checkItems.append(CheckItem(
            amount: amount,
            merchant: merchant,
            source: source,
            suggestedCategory: category,
            suggestedCardID: cardID,
            date: eventDate,
            isMaybeDuplicate: duplicate,
            needsCardSelection: needsCardSelection ? true : nil
        ))
        if persistImmediately { persist() }
        return true
    }

    @discardableResult
    func addBill(_ bill: Bill) -> Bool {
        guard !isWriteBlocked, bill.amount.minorUnits > 0, let value = toPlanCurrency(bill.amount) else { return false }
        var bill = bill
        bill.planValuation = value
        let prior = bills
        let priorPlan = plan
        bills.append(bill)
        return commitBillMutation(prior: prior, priorPlan: priorPlan)
    }

    /// Close only future unpaid occurrences. Overdue and paid records survive.
    func stopBillSeries(_ bill: Bill) -> Bool {
        guard !isWriteBlocked, bills.contains(where: { $0.recurringID == bill.recurringID && $0.seriesClosed != true }) else { return false }
        let prior = bills
        let priorPlan = plan
        let series = bill.recurringID
        bills.removeAll { $0.recurringID == series && !$0.isPaid && $0.dueDate >= startOfToday }
        for index in bills.indices where bills[index].recurringID == series {
            bills[index].seriesClosed = true
        }
        return commitBillMutation(prior: prior, priorPlan: priorPlan)
    }

    private func isOpenAndUpcoming(_ bill: Bill) -> Bool {
        !bill.isPaid && bill.dueDate >= startOfToday
    }

    /// Where an edit to this bill's schedule starts: the bill itself while it is
    /// still to come, else the next one that is. Never the date of a bill already
    /// paid or overdue: those stay, so it would be charged twice.
    func nextEditableDue(for bill: Bill) -> Date {
        // An explicitly selected upcoming occurrence defines the edit boundary.
        if isOpenAndUpcoming(bill) { return bill.dueDate }
        let series = bills.filter { $0.recurringID == bill.recurringID }
        if let next = series.filter(isOpenAndUpcoming).map(\.dueDate).min() { return next }
        let horizon = calendar.date(byAdding: .day, value: 1, to: max(startOfToday, series.map(\.dueDate).max() ?? bill.dueDate)) ?? startOfToday
        let expanded = CycleRoller.materialize(series.isEmpty ? [bill] : series, before: horizon, calendar: calendar)
        return expanded.filter(isOpenAndUpcoming).map(\.dueDate).min() ?? startOfToday
    }

    /// Schedule changes take effect prospectively, never editing historical debt.
    /// Bills due before the one edited keep what they were.
    func replaceBillSeries(_ old: Bill, with replacement: Bill) -> Bool {
        guard !isWriteBlocked, replacement.amount.minorUnits > 0,
              let value = toPlanCurrency(replacement.amount),
              replacement.dueDate >= startOfToday,
              bills.contains(where: { $0.recurringID == old.recurringID && $0.seriesClosed != true }) else { return false }
        let prior = bills
        let priorPlan = plan
        let series = old.recurringID
        let editedDue = nextEditableDue(for: old)
        let edited = bills.first { $0.recurringID == series && $0.dueDate == editedDue }
        let cutoff = calendar.startOfDay(for: editedDue)
        bills.removeAll { $0.recurringID == series && isOpenAndUpcoming($0) && $0.dueDate >= cutoff }
        for index in bills.indices where bills[index].recurringID == series {
            bills[index].seriesClosed = true
        }
        var replacement = replacement
        replacement.planValuation = value
        if replacement.category == nil {
            replacement.category = old.category
            replacement.systemImage = old.systemImage
        }
        // Same schedule: keep its anchor, so rent on the 31st edited in February
        // doesn't become rent on the 28th.
        if let edited, edited.repeats == replacement.repeats,
           calendar.isDate(edited.dueDate, inSameDayAs: replacement.dueDate) {
            replacement.scheduleAnchor = edited.scheduleAnchor
            replacement.occurrenceIndex = edited.occurrenceIndex
        }
        let paidDays = Set(prior.filter { $0.recurringID == series && $0.isPaid }.map { calendar.startOfDay(for: $0.dueDate) })
        if old.isSubscription == true, replacement.isSubscription == true {
            replacement.subscriptionLineageID = old.subscriptionIdentity
        }
        replacement.seriesID = replacement.recurringID
        replacement.scheduleAnchor = replacement.scheduleAnchor ?? replacement.dueDate
        replacement.occurrenceIndex = replacement.occurrenceIndex ?? 0
        let horizon = max(plan.end, paidDays.max() ?? plan.end)
        let generated = CycleRoller.materialize([replacement], before: horizon, calendar: calendar, skippingPaidDays: [replacement.recurringID: paidDays])
        let remaining = generated.filter { !paidDays.contains(calendar.startOfDay(for: $0.dueDate)) }
        guard !remaining.isEmpty else { bills = prior; return false }
        bills.append(contentsOf: remaining)
        return commitBillMutation(prior: prior, priorPlan: priorPlan)
    }

    // MARK: Check list

    @discardableResult
    func confirm(_ item: CheckItem) -> Bool {
        guard !isWriteBlocked,
              let current = checkItems.first(where: { $0.id == item.id }),
              current.needsCardSelection != true else { return false }
        if !payments.contains(where: { $0.id == current.id }) {
            guard current.amount.minorUnits > 0,
                  let account = card(id: current.suggestedCardID), account.isActive,
                  account.currencyCode == current.amount.currencyCode else { return false }
        }
        return commitChecklistItems([current], skipped: 0).updated == 1
    }

    @discardableResult
    func reject(_ item: CheckItem) -> Bool {
        guard !isWriteBlocked, checkItems.contains(where: { $0.id == item.id }) else { return false }
        let previousItems = checkItems
        let previousBills = bills
        let previousPlan = plan
        checkItems.removeAll { $0.id == item.id }
        if writer == nil { persist(); return true }
        do { try commitDurably(); return true }
        catch { checkItems = previousItems; bills = previousBills; plan = previousPlan; return false }
    }

    /// Side-effect-free eligibility shared by the button and the actual mutation.
    var bulkConfirmableCheckItems: [CheckItem] {
        guard !isWriteBlocked else { return [] }
        return checkItems.filter { item in
            guard item.source != .bankAlert, !item.isMaybeDuplicate,
                  item.needsCardSelection != true, item.amount.minorUnits > 0,
                  let account = card(id: item.suggestedCardID), account.isActive,
                  account.currencyCode == item.amount.currencyCode else { return false }
            return true
        }
    }

    /// Confirm the eligible batch in one durable write, or leave the inbox and ledger intact.
    @discardableResult
    func confirmAll() -> BulkEditOutcome {
        guard !isWriteBlocked else {
            return BulkEditOutcome(updated: 0, skipped: checkItems.count, failed: true)
        }
        let items = bulkConfirmableCheckItems
        let skipped = checkItems.count - items.count
        guard !items.isEmpty else {
            return BulkEditOutcome(updated: 0, skipped: skipped, failed: false)
        }

        return commitChecklistItems(items, skipped: skipped)
    }

    private func commitChecklistItems(_ items: [CheckItem], skipped: Int) -> BulkEditOutcome {
        let priorPayments = payments
        let priorItems = checkItems
        let priorBills = bills
        let priorPlan = plan
        var confirmed = Set<UUID>()
        var existing = Set(payments.map(\.id))
        var touchedPreCycle = false
        for item in items {
            let payment = item.asPayment
            if existing.insert(payment.id).inserted {
                payments.append(withPlanAmount(payment))
                if payment.date < plan.start { touchedPreCycle = true }
            }
            confirmed.insert(item.id)
        }
        checkItems.removeAll { confirmed.contains($0.id) }
        if touchedPreCycle {
            refreshOpeningCash()
            clampSetAsideToAvailable()
        }
        // In-memory previews and fixtures follow the same derived-state rules.
        if writer == nil {
            persist()
            return BulkEditOutcome(updated: confirmed.count, skipped: skipped, failed: false)
        }
        do {
            try commitDurably()
            return BulkEditOutcome(updated: confirmed.count, skipped: skipped, failed: false)
        } catch {
            payments = priorPayments
            checkItems = priorItems
            bills = priorBills
            plan = priorPlan
            return BulkEditOutcome(updated: 0, skipped: skipped, failed: true)
        }
    }

    /// After "Fix it", drop the item if the edited payment was saved.
    @discardableResult
    func resolveIfSaved(_ item: CheckItem) -> Bool {
        guard payments.contains(where: { $0.id == item.id }) else { return true }
        return reject(item)
    }
}
