import Foundation

struct CardCycleFlow: Equatable, Sendable {
    var income: Int = 0
    var expenses: Int = 0
}

extension MoneyStore {
    /// External flows in each card's own currency, computed once per relevant domain revision.
    var cardCycleFlows: [UUID: CardCycleFlow] {
        let (cards, payments, plan) = (self.cards, self.payments, self.plan)
        let cutoff = effectiveDateCutoff
        if let cached = cardCycleFlowsCache,
           cached.cardsRevision == cardsRevision,
           cached.paymentsRevision == paymentsRevision,
           cached.planRevision == planRevision,
           cached.cutoff == cutoff {
            return cached.value
        }
        let currencies = Dictionary(uniqueKeysWithValues: cards.map { ($0.id, $0.currencyCode) })
        var flows = Dictionary(uniqueKeysWithValues: cards.map { ($0.id, CardCycleFlow()) })
        for payment in payments where payment.date < cutoff && plan.contains(payment.date) {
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
        cardCycleFlowsCache = (cardsRevision, paymentsRevision, planRevision, cutoff, flows)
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
    func rollCyclesIfNeeded(persistImmediately: Bool = true) -> Bool {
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
            summary.spent.minorUnits != 0 || summary.billsDue > 0 || summary.hasUnpricedPayments == true ? summary : nil
        }
        if persistImmediately { persist() }
        return true
    }

    func dismissCycleSummary() {
        guard !isWriteBlocked, unseenCycleSummary != nil else { return }
        unseenCycleSummary = nil
        persist()
    }

    /// The start of tomorrow. Balances and income count transactions through the end
    /// of the local day; anything dated later waits for its own day.
    var effectiveDateCutoff: Date {
        // Read the clock even on a cache hit so Observation tracks midnight.
        let (now, calendar) = (self.now, self.calendar)
        if let cached = dateCutoffCache, cached.clockRevision == clockRevision { return cached.value }
        let value = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: now)) ?? now
        dateCutoffCache = (clockRevision, value)
        return value
    }

    func syncDerivedLimit() {
        guard let derived = CycleRoller.limit(for: plan, payments: payments, cards: cards, incomeBefore: effectiveDateCutoff) else { return }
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

    struct PlanDraftBasisKey: Equatable {
        let paydayStart: Date
        let spendable: [Card.ID: Bool]
        let cardsRevision: Int
        let paymentsRevision: Int
        let billsRevision: Int
        let planRevision: Int
        let ratesRevision: Int
        let goalsRevision: Int
        let clockRevision: Int
    }

    struct PlanDraftBasis: Equatable, Sendable {
        enum ReserveValidation: Equatable, Sendable {
            case invalid
            case exceedsCap(Money)
            case valid(Money)

            var money: Money? {
                switch self {
                case .invalid: nil
                case .exceedsCap(let m), .valid(let m): m
                }
            }
        }

        let reserveCap: Int
        let previewCash: Money
        let previewCycleLimit: Money
        let hasAnySpendableCard: Bool
        let currencyCode: String

        /// O(1) numeric validation against the cached draft cap (zero payment/bill rescans).
        func validateReserve(_ major: Decimal?) -> ReserveValidation {
            guard let major, major >= 0,
                  let amount = Money.checked(major: major, currencyCode: currencyCode) else {
                return .invalid
            }
            return amount.minorUnits > reserveCap ? .exceedsCap(amount) : .valid(amount)
        }
    }

    /// Cached immutable draft basis for `EditPlanSheet`. Rebuilt only when payday,
    /// staged spendable overrides, or relevant financial revisions change — never when
    /// typing into the reserve/put-aside text field.
    func planDraftBasis(payday: Date, spendable: [Card.ID: Bool]) -> PlanDraftBasis {
        let (cards, payments, bills, plan, rates, goals, now, calendar) =
            (self.cards, self.payments, self.bills, self.plan, self.rates, self.savingsGoals, self.now, self.calendar)
        _ = (goals, now)
        let tomorrow = calendar.date(byAdding: .day, value: 1, to: startOfToday) ?? startOfToday
        let paydayStart = max(calendar.startOfDay(for: payday), tomorrow)
        let key = PlanDraftBasisKey(
            paydayStart: paydayStart,
            spendable: spendable,
            cardsRevision: cardsRevision,
            paymentsRevision: paymentsRevision,
            billsRevision: billsRevision,
            planRevision: planRevision,
            ratesRevision: ratesRevision,
            goalsRevision: goalsRevision,
            clockRevision: clockRevision
        )
        if let cached = planDraftBasisCache, cached.key == key {
            return cached.value
        }

        let currencyCode = self.currencyCode
        let convert: (Money) -> Money? = { rates?.convert($0, to: currencyCode) }

        // Cards as displayed in EditPlanSheet toggles (used for previewCash & previewCycleLimit).
        let displayStagedCards = cards.map { card in
            var copy = card
            copy.isSpendable = spendable[card.id] ?? card.isSpendable
            return copy
        }
        // Cards filtered by commit eligibility (used for reserveCap).
        let commitStagedCards = cards.map { card in
            var copy = card
            if card.isActive, let value = spendable[card.id], !value || !hasLinkedSavingsGoal(cardID: card.id) {
                copy.isSpendable = value
            }
            return copy
        }

        let previewCashUnits = CycleRoller.spendableCash(
            at: tomorrow,
            cards: displayStagedCards,
            payments: payments,
            currencyCode: currencyCode,
            convert: convert
        )
        let previewCash = Money(minorUnits: previewCashUnits, currencyCode: currencyCode)

        let previewCycleLimit: Money
        if plan.cycleOpeningCash != nil {
            var previewPlan = plan
            previewPlan.end = paydayStart
            previewPlan.cycleOpeningCash = CycleRoller.spendableCash(
                at: previewPlan.start,
                cards: displayStagedCards,
                payments: payments,
                currencyCode: currencyCode,
                convert: convert
            )
            previewCycleLimit = CycleRoller.limit(for: previewPlan, payments: payments, cards: displayStagedCards, incomeBefore: tomorrow) ?? plan.limit
        } else {
            previewCycleLimit = plan.limit
        }

        var draft = plan
        draft.end = paydayStart
        draft.setAside = nil
        if draft.cycleOpeningCash != nil {
            draft.cycleOpeningCash = CycleRoller.spendableCash(
                at: draft.start,
                cards: commitStagedCards,
                payments: payments,
                currencyCode: currencyCode,
                convert: convert
            )
            if let limit = CycleRoller.limit(for: draft, payments: payments, cards: commitStagedCards, incomeBefore: tomorrow) {
                draft.limit = limit
            }
        }
        let expanded = CycleRoller.materialize(bills, before: draft.end, calendar: calendar)
        let cap = reserveCap(plan: draft, payments: payments, bills: expanded, rates: rates)

        let basis = PlanDraftBasis(
            reserveCap: cap,
            previewCash: previewCash,
            previewCycleLimit: previewCycleLimit,
            hasAnySpendableCard: displayStagedCards.contains(where: \.isSpendable),
            currencyCode: currencyCode
        )
        planDraftBasisBuildCount &+= 1
        planDraftBasisCache = (key, basis)
        return basis
    }

    /// Pure draft calculation, using the same obligation and spending rules as commit.
    func planDraftReserveCap(payday: Date, spendable: [Card.ID: Bool]) -> Int {
        planDraftBasis(payday: payday, spendable: spendable).reserveCap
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
        let value = CycleRoller.spendableCash(
            at: effectiveDateCutoff,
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

    /// Only reserve unpaid occurrences between the original and hypothetical
    /// boundaries. Materialized copies stay out of the ledger.
    func delayedBillCost(days: Int) -> Int? {
        guard (0...14).contains(days) else { return nil }
        if days == 0 { return 0 }
        let (plan, bills, calendar, rates) = (self.plan, self.bills, self.calendar, self.rates)
        if let cache = delayedBillsCache, cache.revision == revision, cache.delay == days { return cache.value }
        guard let end = calendar.date(byAdding: .day, value: days, to: plan.end) else { return nil }
        var total = 0
        for bill in CycleRoller.materialize(bills, before: end, calendar: calendar)
            where !bill.isPaid && bill.dueDate >= plan.end && bill.dueDate < end {
            if bill.isValuationPending(planCurrency: plan.currencyCode),
               rates?.convert(bill.amount, to: plan.currencyCode) == nil {
                delayedBillsCache = (revision, days, nil)
                return nil
            }
            total = total.addingClamped(bill.reservedUnits(in: plan.currencyCode, rates: rates))
        }
        delayedBillsCache = (revision, days, total)
        return total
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
        if let cached = billsThisPeriodCache,
           cached.billsRevision == billsRevision,
           cached.planRevision == planRevision {
            return cached.value
        }
        let value = bills.filter { $0.dueDate < plan.end && (!$0.isPaid || plan.contains($0.dueDate) || $0.paidOn.map { plan.contains($0) } == true) }.sorted { $0.dueDate < $1.dueDate }
        billsThisPeriodCache = (billsRevision, planRevision, value)
        return value
    }

    func todaysPayments(for filter: CardFilter) -> [Payment] {
        let (payments, now, calendar) = (self.payments, self.now, self.calendar)
        if let cached = todaysPaymentsCache,
           cached.paymentsRevision == paymentsRevision,
           cached.clockRevision == clockRevision,
           let value = cached.values[filter] {
            return value
        }
        let today = calendar.startOfDay(for: now)
        let tomorrow = calendar.date(byAdding: .day, value: 1, to: today) ?? now
        let value = payments
            .filter { $0.date >= today && $0.date < tomorrow && filter.includes($0) }
            .newestFirst()
        if todaysPaymentsCache?.paymentsRevision != paymentsRevision || todaysPaymentsCache?.clockRevision != clockRevision {
            todaysPaymentsCache = (paymentsRevision, clockRevision, [:])
        }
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
        _ = (now, calendar)
        if let cached = maxSetAsideCache, cached.revision == revision { return cached.value }
        let value = reserveCap(plan: plan, payments: payments, bills: bills, rates: rates)
        maxSetAsideCache = (revision, value)
        return value
    }

    func reserveCap(plan: SpendingPlan, payments: [Payment], bills: [Bill], rates: RateTable?) -> Int {
        let billed = bills.filter { $0.dueDate < plan.end && (!$0.isPaid || plan.contains($0.dueDate) || $0.paidOn.map { plan.contains($0) } == true) }
            .map { $0.reservedUnits(in: plan.currencyCode, rates: rates, unresolvedHold: max(0, plan.spendable)) }
            .clampedSum
        let cutoff = effectiveDateCutoff
        let everyday = payments.filter { plan.contains($0.date) && $0.date < cutoff && $0.isSpending && $0.isEveryday }
            .map { $0.allowanceUnits(in: plan.currencyCode, rates: rates, unresolvedHold: max(0, plan.limit.minorUnits)) }
            .clampedSum
        return max(0, plan.limit.minorUnits.subtractingClamped(billed).subtractingClamped(everyday))
    }

    func spent(on category: SpendCategory) -> Int {
        let (plan, payments) = (self.plan, self.payments)
        let cutoff = effectiveDateCutoff
        if let cached = categorySpentCache,
           cached.paymentsRevision == paymentsRevision,
           cached.planRevision == planRevision,
           cached.cutoff == cutoff {
            return cached.value[category] ?? 0
        }
        var totals: [SpendCategory: Int] = [:]
        for payment in payments where payment.date < cutoff && plan.contains(payment.date) && payment.isSpending {
            totals[payment.category, default: 0] = totals[payment.category, default: 0].addingClamped(payment.planAmount.minorUnits)
        }
        categorySpentCache = (paymentsRevision, planRevision, cutoff, totals)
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
        let corrections = card.balanceAdjustments ?? []
        var total = card.openingBalance.addingClamped(movement)
        if !corrections.isEmpty {
            let cutoff = effectiveDateCutoff
            let adjustment = corrections.lazy.filter { $0.date < cutoff }.map { $0.delta.minorUnits }.clampedSum
            total = total.addingClamped(adjustment)
        }
        return Money(minorUnits: total, currencyCode: card.currencyCode)
    }

    /// Each card's payments added up, in one pass over all payments rather than one
    /// pass per card. In the card's own currency (payments are typed in it).
    /// Keyed on `paymentsRevision` and the day, so FX/bill/plan changes reuse cached
    /// balances while a payment dated tomorrow still lands at midnight.
    private var paymentMovements: [Card.ID: Int] {
        let payments = self.payments
        let cutoff = effectiveDateCutoff
        if let cached = balancesCache, cached.paymentsRevision == paymentsRevision, cached.cutoff == cutoff { return cached.value }
        var totals: [Card.ID: Int] = [:]
        for payment in payments where payment.date < cutoff {
            payment.accumulateMovements(into: &totals)
        }
        balancesBuildCount &+= 1
        balancesCache = (paymentsRevision, cutoff, totals)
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
        cardSummaries(locale: AppLanguage.activeEffectiveLocale())
    }

    func cardSummaries(locale: Locale) -> [CardSummary] {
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
            inflected("^[\(missing) card](inflect: true) waiting for rates", locale: locale)
        } else if owingCount > 0 {
            inflected("What you owe on ^[\(owingCount) card](inflect: true) isn't taken off", locale: locale)
        } else if trackedCount > 0 {
            inflected("^[\(trackedCount) card](inflect: true) tracked but not counted", locale: locale)
        } else if convertedAny {
            AppLanguage.localized("Across your cards, at today's rate", locale: locale)
        } else {
            AppLanguage.localized("Across the cards you live on", locale: locale)
        }
        let all = CardSummary(
            id: .all,
            name: AppLanguage.localized("To spend", locale: locale),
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
                caption: cardCaption(for: card, locale: locale),
                isSpendable: card.isSpendable
            )
        }
    }

    /// O(1) card lookup backed by a `cardsRevision`-keyed dictionary.
    func card(id: Card.ID) -> Card? {
        let cards = self.cards
        if let cached = cardsByIDCache, cached.cardsRevision == cardsRevision {
            return cached.value[id]
        }
        var map: [Card.ID: Card] = [:]
        map.reserveCapacity(cards.count)
        for card in cards {
            if map[card.id] == nil { map[card.id] = card }
        }
        cardsByIDCache = (cardsRevision, map)
        return map[id]
    }

    /// What sits under a card's balance in the stack. `nil` keeps the tile's own
    /// default, "Money you have", which is true only of a card in credit.
    private func cardCaption(for card: Card, locale: Locale) -> String? {
        if !card.isSpendable { return AppLanguage.localized("Tracked, not spent from", locale: locale) }
        if balance(of: card).isNegative { return AppLanguage.localized("Money you owe", locale: locale) }
        return nil
    }
}
