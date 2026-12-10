import Foundation

struct CardCycleFlow: Equatable, Sendable {
    var income: Int = 0
    var expenses: Int = 0
}

extension MoneyStore {
    /// External flows in each card's own currency, computed once per store revision.
    var cardCycleFlows: [UUID: CardCycleFlow] {
        let (cards, payments, plan) = (self.cards, self.payments, self.plan)
        if let cached = cardCycleFlowsCache, cached.revision == revision { return cached.value }
        let currencies = Dictionary(uniqueKeysWithValues: cards.map { ($0.id, $0.currencyCode) })
        var flows = Dictionary(uniqueKeysWithValues: cards.map { ($0.id, CardCycleFlow()) })
        for payment in payments where plan.contains(payment.date) {
            guard currencies[payment.cardID] == payment.amount.currencyCode else { continue }
            switch payment.kind {
            case .moneyIn:
                flows[payment.cardID, default: CardCycleFlow()].income = (flows[payment.cardID]?.income ?? 0).addingClamped(payment.amount.minorUnits)
            case .moneyOut:
                flows[payment.cardID, default: CardCycleFlow()].expenses = (flows[payment.cardID]?.expenses ?? 0).addingClamped(payment.amount.minorUnits)
            case .move:
                continue
            }
        }
        cardCycleFlowsCache = (revision, flows)
        return flows
    }

    // MARK: Pay cycles

    /// Moves the plan on when payday has passed, closing every cycle that ended
    /// while the app was shut. Called at launch and whenever the app comes forward.
    ///
    /// Without this the plan's dates stay where onboarding left them: `daysLeft`
    /// clamps to 1, every new payment falls outside the plan and stops counting,
    /// and the daily number freezes at the whole limit for ever.
    @discardableResult
    func rollCyclesIfNeeded() -> Bool {
        guard !isWriteBlocked, !(sharing.isActive && !sharing.isOwner) else { return false }
        let currencyCode = self.currencyCode
        let rates = self.rates
        guard let result = CycleRoller.roll(
            plan: plan,
            bills: bills,
            payments: payments,
            cards: cards,
            now: now,
            calendar: calendar,
            convert: { rates?.convert($0, to: currencyCode) }
        ) else { return false }

        plan = result.plan
        bills = result.bills
        archivedCycles.append(contentsOf: result.archived)
        // Two years of history is plenty to look back over.
        if archivedCycles.count > 24 {
            archivedCycles.removeFirst(archivedCycles.count - 24)
        }
        // Several cycles can close at once; the newest is the one worth showing,
        // and only if anything happened in it. A cycle that rolled with nothing
        // spent and no bill due has nothing to report, and "£700 left over, 0 of
        // 0 bills paid" is a card asking to be dismissed.
        unseenCycleSummary = result.archived.last.flatMap { summary in
            summary.spent.minorUnits != 0 || summary.billsDue > 0 ? summary : nil
        }
        persist()
        return true
    }

    func dismissCycleSummary() {
        guard !isWriteBlocked, unseenCycleSummary != nil else { return }
        unseenCycleSummary = nil
        persist()
    }

    /// L is derived, not typed: the cash this cycle opened with plus money that has
    /// arrived since. Run before every save so no path can leave it stale.
    func syncDerivedLimit() {
        guard let derived = CycleRoller.limit(for: plan, payments: payments, cards: cards) else { return }
        if derived != plan.limit {
            plan.limit = derived
        }
        if let setAside = plan.setAside, setAside > plan.limit.minorUnits {
            let clamped = max(0, plan.limit.minorUnits)
            plan.setAside = clamped == 0 ? nil : clamped
        }
    }

    /// Changes the pay cycle from Settings: a new payday, a different rhythm, or
    /// cards moving in and out of the daily number.
    func updatePlan(payday: Date, rhythm: PayRhythm) {
        guard !isWriteBlocked else { return }
        applyPlanDates(payday: payday, rhythm: rhythm)
        persist()
    }

    private func applyPlanDates(payday: Date, rhythm: PayRhythm) {
        let end = max(calendar.startOfDay(for: payday), calendar.date(byAdding: .day, value: 1, to: startOfToday) ?? startOfToday)
        let keepAnchor = rhythm == .monthly && plan.rhythm == .monthly
            && calendar.isDate(end, inSameDayAs: plan.end)
        let anchor = keepAnchor ? plan.resolvedMonthlyAnchor(calendar: calendar) : calendar.component(.day, from: end)
        plan.end = end
        plan.rhythm = rhythm
        plan.monthlyAnchorDay = rhythm == .monthly ? anchor : nil
        refreshOpeningCash()
        clampSetAsideToAvailable()
    }

    enum PlanDraftResult: Equatable {
        case saved, invalidAmount, unavailableAccount, exceedsReserve, writeFailed
    }

    /// Pure draft calculation, using the same obligation and spending rules as commit.
    func planDraftReserveCap(payday: Date, spendable: [Card.ID: Bool]) -> Int {
        var draft = plan
        draft.end = max(calendar.startOfDay(for: payday), calendar.date(byAdding: .day, value: 1, to: startOfToday) ?? startOfToday)
        draft.setAside = nil
        let staged = cards.map { card in
            var copy = card
            if card.isActive, let value = spendable[card.id], !value || !hasLinkedSavingsGoal(cardID: card.id) {
                copy.isSpendable = value
            }
            return copy
        }
        if draft.cycleOpeningCash != nil {
            draft.cycleOpeningCash = CycleRoller.spendableCash(at: draft.start, cards: staged, payments: payments, currencyCode: currencyCode, convert: { self.rates?.convert($0, to: self.currencyCode) })
            if let limit = CycleRoller.limit(for: draft, payments: payments, cards: staged) { draft.limit = limit }
        }
        let expanded = CycleRoller.materialize(bills, before: draft.end, calendar: calendar)
        return reserveCap(plan: draft, payments: payments, bills: expanded, rates: rates)
    }

    /// Save the complete draft once, or restore all touched financial state.
    @discardableResult
    func commitPlanDraft(payday: Date, rhythm: PayRhythm, spendable: [Card.ID: Bool], setAside: Int) -> Bool {
        commitPlanDraftDetailed(payday: payday, rhythm: rhythm, spendable: spendable, setAside: setAside) == .saved
    }

    func commitPlanDraftDetailed(payday: Date, rhythm: PayRhythm, spendable: [Card.ID: Bool], setAside: Int) -> PlanDraftResult {
        guard !isWriteBlocked else { return .writeFailed }
        guard setAside >= 0 else { return .invalidAmount }
        guard !spendable.contains(where: { id, value in
            card(id: id)?.isActive != true || (value && hasLinkedSavingsGoal(cardID: id))
        }) else { return .unavailableAccount }
        let priorCards = cards
        let priorPlan = plan
        let priorBills = bills
        for index in cards.indices where cards[index].isActive {
            if let value = spendable[cards[index].id] { cards[index].isSpendable = value }
        }
        plan.setAside = nil
        applyPlanDates(payday: payday, rhythm: rhythm)
        let expanded = CycleRoller.materialize(bills, before: plan.end, calendar: calendar)
        if expanded != bills { bills = expanded }
        syncDerivedLimit()
        guard setAside <= maxSetAside else {
            cards = priorCards; plan = priorPlan; bills = priorBills
            return .exceedsReserve
        }
        plan.setAside = setAside == 0 ? nil : setAside
        if writer == nil { persist(); return .saved }
        do { try commitDurably(); return .saved }
        catch { cards = priorCards; plan = priorPlan; bills = priorBills; return .writeFailed }
    }

    /// Re-clamps `plan.setAside` after materializing bills and refreshing `plan.limit`
    /// so structural plan/card changes cannot leave `plan.spendable` negative.
    func clampSetAsideToAvailable() {
        guard let current = plan.setAside else { return }
        let expanded = CycleRoller.materialize(bills, before: plan.end, calendar: calendar)
        if expanded != bills { bills = expanded }
        syncDerivedLimit()
        let clamped = min(current, maxSetAside)
        plan.setAside = clamped == 0 ? nil : clamped
    }

    /// Re-reads the cash this cycle opened with. Needed when the cards it is
    /// derived from change: a card added, removed, or moved in or out of spending.
    ///
    /// A plan whose limit was typed in rather than derived keeps it. Switching one
    /// over mid-cycle would change the number under someone without being asked;
    /// its first rollover takes it over instead.
    func refreshOpeningCash() {
        guard plan.cycleOpeningCash != nil else { return }
        let currencyCode = self.currencyCode
        let rates = self.rates
        plan.cycleOpeningCash = CycleRoller.spendableCash(
            at: plan.start,
            cards: cards,
            payments: payments,
            currencyCode: currencyCode,
            convert: { rates?.convert($0, to: currencyCode) }
        )
    }

    // MARK: Derived numbers

    var currencyCode: String { plan.currencyCode }

    /// The card bills and caught payments come out of: the chosen one, else the
    /// first card that is actually lived on, else the first card there is.
    var defaultCard: Card? {
        if let defaultCardID, let chosen = card(id: defaultCardID), chosen.isActive { return chosen }
        return activeCards.first(where: \.isSpendable) ?? activeCards.first ?? cards.first
    }

    /// Money that can be spent right now, across the cards that are lived on,
    /// in the plan's currency.
    var spendableCash: Money {
        let currencyCode = self.currencyCode
        let rates = self.rates
        let tomorrow = calendar.date(byAdding: .day, value: 1, to: startOfToday) ?? now
        let value = CycleRoller.spendableCash(
            at: tomorrow,
            cards: activeCards,
            payments: payments,
            currencyCode: currencyCode,
            convert: { rates?.convert($0, to: currencyCode) }
        )
        return Money(minorUnits: value, currencyCode: currencyCode)
    }

    var allowance: DailyAllowance {
        // Read every input first, even on a cache hit, so Observation still
        // tracks them and views update when they change.
        let rates = self.rates
        let (plan, payments, bills, now, calendar) = (self.plan, self.payments, self.bills, self.now, self.calendar)
        if let cached = allowanceCache, cached.revision == revision { return cached.value }
        let value = AllowanceCalculator.compute(plan: plan, payments: payments, bills: bills, now: now, calendar: calendar, rates: rates)
        allowanceCache = (revision, value)
        return value
    }

    var forecast: PaydayForecast {
        let rates = self.rates
        let (plan, payments, bills, now, calendar) = (self.plan, self.payments, self.bills, self.now, self.calendar)
        if let cached = forecastCache, cached.revision == revision { return cached.value }
        let value = PaydayForecast.compute(plan: plan, payments: payments, bills: bills, now: now, calendar: calendar, rates: rates)
        forecastCache = (revision, value)
        return value
    }

    var startOfToday: Date { calendar.startOfDay(for: now) }

    var daysUntilPayday: Int {
        AllowanceCalculator.daysLeft(from: startOfToday, to: plan.end, calendar: calendar)
    }

    /// Next three unpaid bills, soonest first.
    var upcomingBills: [Bill] {
        Array(bills.filter { !$0.isPaid }.sorted { $0.dueDate < $1.dueDate }.prefix(3))
    }

    var billsThisPeriod: [Bill] {
        let (bills, plan) = (self.bills, self.plan)
        if let cached = billsThisPeriodCache, cached.revision == revision { return cached.value }
        let value = bills.filter { $0.dueDate < plan.end && (!$0.isPaid || plan.contains($0.dueDate) || $0.paidOn.map { plan.contains($0) } == true) }.sorted { $0.dueDate < $1.dueDate }
        billsThisPeriodCache = (revision, value)
        return value
    }

    func todaysPayments(for filter: CardFilter) -> [Payment] {
        let (payments, now, calendar) = (self.payments, self.now, self.calendar)
        if let cached = todaysPaymentsCache, cached.revision == revision,
           let value = cached.values[filter] { return value }
        let today = calendar.startOfDay(for: now)
        let tomorrow = calendar.date(byAdding: .day, value: 1, to: today) ?? now
        let value = payments
            .filter { $0.date >= today && $0.date < tomorrow && filter.includes($0) }
            .newestFirst()
        if todaysPaymentsCache?.revision != revision { todaysPaymentsCache = (revision, [:]) }
        todaysPaymentsCache?.values[filter] = value
        return value
    }

    /// O(1) daily allowance preview during 120 Hz Plan split drags.
    func previewDailyAmount(setAside: Int) -> Int {
        let rates = self.rates
        let (plan, payments, bills, now, calendar) = (self.plan, self.payments, self.bills, self.now, self.calendar)
        let clamped = min(max(0, setAside), maxSetAside)
        let basis: AllowancePreviewBasis?
        if let cached = allowancePreviewBasisCache, cached.revision == revision {
            basis = cached.value
        } else {
            let computed = AllowanceCalculator.previewBasis(plan: plan, payments: payments, bills: bills, now: now, calendar: calendar, rates: rates)
            allowancePreviewBasisCache = (revision, computed)
            basis = computed
        }
        if let basis {
            return basis.dailyAmount(setAside: clamped)
        }
        var preview = plan
        preview.setAside = clamped
        return AllowanceCalculator.compute(plan: preview, payments: payments, bills: bills, now: now, calendar: calendar, rates: rates).dailyAmount
    }

    /// Bills due this period, in plan-currency minor units.
    var billsTotalThisPeriod: Int {
        billsThisPeriod.map { $0.reservedUnits(in: currencyCode, rates: rates, unresolvedHold: max(0, plan.spendable)) }.clampedSum
    }

    /// The most Plan's split can put aside: what isn't already billed or spent.
    var maxSetAside: Int {
        let rates = self.rates
        let (plan, payments, bills) = (self.plan, self.payments, self.bills)
        if let cached = maxSetAsideCache, cached.revision == revision { return cached.value }
        let value = reserveCap(plan: plan, payments: payments, bills: bills, rates: rates)
        maxSetAsideCache = (revision, value)
        return value
    }

    private func reserveCap(plan: SpendingPlan, payments: [Payment], bills: [Bill], rates: RateTable?) -> Int {
        let billed = bills.filter { $0.dueDate < plan.end && (!$0.isPaid || plan.contains($0.dueDate) || $0.paidOn.map { plan.contains($0) } == true) }
            .map { $0.reservedUnits(in: plan.currencyCode, rates: rates, unresolvedHold: max(0, plan.spendable)) }
            .clampedSum
        let everyday = payments.filter { plan.contains($0.date) && $0.isSpending && $0.isEveryday }
            .map { $0.allowanceUnits(in: plan.currencyCode, rates: rates, unresolvedHold: max(0, plan.limit.minorUnits)) }
            .clampedSum
        return max(0, plan.limit.minorUnits.subtractingClamped(billed).subtractingClamped(everyday))
    }

    func spent(on category: SpendCategory) -> Int {
        let (plan, payments) = (self.plan, self.payments)
        if let cached = categorySpentCache, cached.revision == revision {
            return cached.value[category] ?? 0
        }
        var totals: [SpendCategory: Int] = [:]
        for payment in payments where plan.contains(payment.date) && payment.isSpending {
            totals[payment.category, default: 0] = totals[payment.category, default: 0].addingClamped(payment.planAmount.minorUnits)
        }
        categorySpentCache = (revision, totals)
        return totals[category] ?? 0
    }

    var spendingAnomalies: [SpendingAnomalyDetector.Insight] {
        let rates = self.rates
        let (plan, payments, bills, now, calendar) = (self.plan, self.payments, self.bills, self.now, self.calendar)
        _ = rates
        if let cached = spendingAnomaliesCache, cached.revision == revision { return cached.value }
        let value = SpendingAnomalyDetector.detect(
            payments: payments,
            bills: bills,
            plan: plan,
            allowance: allowance,
            now: now,
            calendar: calendar
        )
        spendingAnomaliesCache = (revision, value)
        return value
    }

    func balance(of card: Card) -> Money {
        let movement = paymentMovements[card.id] ?? 0
        return Money(minorUnits: card.openingBalance.addingClamped(movement).addingClamped((card.balanceAdjustments ?? []).map { $0.delta.minorUnits }.clampedSum), currencyCode: card.currencyCode)
    }

    /// Each card's payments added up, in one pass over all payments rather than one
    /// pass per card. In the card's own currency (payments are typed in it).
    private var paymentMovements: [Card.ID: Int] {
        let payments = self.payments
        _ = self.cards
        if let cached = balancesCache, cached.revision == revision { return cached.value }
        var totals: [Card.ID: Int] = [:]
        for payment in payments {
            payment.accumulateMovements(into: &totals)
        }
        balancesCache = (revision, totals)
        return totals
    }

    /// The stack's tiles: the money you can spend first, then each card.
    ///
    /// The total covers the cards you live on, and counts no card below zero.
    /// What you owe on a credit card is an obligation, not negative cash, so
    /// netting it off made the top tile show less than the single card under it.
    /// Debt against what you own is a different question, and Your total answers it.
    ///
    /// `CycleRoller.spendableCash` clamps the total instead of each card, on
    /// purpose: an overdrawn current account really does leave less to share out
    /// between now and payday, and the daily number should take the cautious read.
    var cardSummaries: [CardSummary] {
        var total = 0
        var convertedAny = false
        var missing = 0
        for card in activeCards where card.isSpendable {
            let balance = balance(of: card)
            if card.currencyCode == currencyCode {
                total = total.addingClamped(max(0, balance.minorUnits))
            } else if let converted = toPlanCurrency(balance) {
                total = total.addingClamped(max(0, converted.minorUnits))
                convertedAny = true
            } else {
                missing += 1
            }
        }
        let trackedCount = activeCards.count { !$0.isSpendable }
        let owingCount = activeCards.count { $0.isSpendable && balance(of: $0).isNegative }
        let caption: String? = if missing > 0 {
            inflected("^[\(missing) card](inflect: true) waiting for rates")
        } else if owingCount > 0 {
            inflected("What you owe on ^[\(owingCount) card](inflect: true) isn't taken off")
        } else if trackedCount > 0 {
            inflected("^[\(trackedCount) card](inflect: true) tracked but not counted")
        } else if convertedAny {
            String(localized: "Across your cards, at today's rate")
        } else {
            String(localized: "Across the cards you live on")
        }
        let all = CardSummary(
            id: .all,
            name: String(localized: "To spend"),
            balance: Money(minorUnits: total, currencyCode: currencyCode),
            tint: .ink,
            lastFour: nil,
            caption: caption
        )
        return [all] + cards.map { card in
            CardSummary(
                id: .card(card.id),
                name: card.name,
                balance: balance(of: card),
                tint: card.tint,
                lastFour: card.lastFour,
                // A card you don't live on still shows its money, and a card in
                // the red shows what it is. Neither is "money you have".
                caption: cardCaption(for: card),
                isSpendable: card.isSpendable
            )
        }
    }

    func card(id: Card.ID) -> Card? {
        cards.first { $0.id == id }
    }

    /// What sits under a card's balance in the stack. `nil` keeps the tile's own
    /// default, "Money you have", which is true only of a card in credit.
    private func cardCaption(for card: Card) -> String? {
        if !card.isSpendable { return String(localized: "Tracked, not spent from") }
        if balance(of: card).isNegative { return String(localized: "Money you owe") }
        return nil
    }
}
