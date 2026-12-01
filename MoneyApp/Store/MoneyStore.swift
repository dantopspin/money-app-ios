import Foundation
import Observation

/// The single source of truth for money data. Views read it from the environment.
@MainActor
@Observable
final class MoneyStore {
    var cards: [Card] { didSet { revision &+= 1 } }
    var payments: [Payment] { didSet { revision &+= 1 } }
    var bills: [Bill] { didSet { revision &+= 1 } }
    var plan: SpendingPlan { didSet { revision &+= 1 } }
    var checkItems: [CheckItem]
    var debts: [Debt]
    var things: [OwnedThing]
    /// Today's exchange rates (cached on disk; refreshed when the app opens).
    var rates: RateTable?

    /// The last save or delete, while its Undo is still offered.
    private(set) var lastChange: UndoableChange?
    /// Set when saving to disk fails, so the UI can say so.
    var saveError: String?
    /// A failed launch read blocks writes and financial UI until the file can be read.
    private(set) var recoveryRequired = false

    /// Injected so previews and tests can pin "today".
    var now: Date { didSet { revision &+= 1 } }
    var calendar: Calendar { didSet { revision &+= 1 } }

    /// Bumped when anything the derived numbers read changes. Views re-read
    /// `allowance`, `forecast` and balances many times per change (every key press
    /// in Add); with this they're worked out once per change instead.
    @ObservationIgnored private var revision = 0
    @ObservationIgnored private var allowanceCache: (revision: Int, value: DailyAllowance)?
    @ObservationIgnored private var forecastCache: (revision: Int, value: PaydayForecast)?
    @ObservationIgnored private var balancesCache: (revision: Int, value: [Card.ID: Int])?
    /// The widget's last published data, so saving doesn't read the widget file back each time.
    @ObservationIgnored var lastWidgetSnapshot: WidgetSnapshot?

    @ObservationIgnored private var undoTask: Task<Void, Never>?
    /// Something the person asked for failed. Shown under Undo's place, then clears itself.
    private(set) var notice: StatusNotice?
    /// Set after joining someone's plan; RootView shows the welcome sheet once.
    var sharedWelcome: SharedPlanWelcome?
    @ObservationIgnored private var noticeTask: Task<Void, Never>?
    /// The shared plan, when there is one. Observable on its own.
    @ObservationIgnored let sharing: SharedPlanService

    init(snapshot: MoneySnapshot, now: Date = .now, calendar: Calendar = .current) {
        cards = snapshot.cards
        payments = snapshot.payments
        bills = snapshot.bills
        plan = snapshot.plan
        checkItems = snapshot.checkItems
        debts = snapshot.debts
        things = snapshot.things
        rates = ExchangeRateService.cached()
        sharing = SharedPlanService()
        self.now = now
        self.calendar = calendar
    }

    /// The app's one store. Siri and Shortcuts intents run in the app process
    /// and use the same instance, so the screen updates as they save.
    static let shared = MoneyStore.launch()

    /// Saved data if there is any, otherwise the sample month.
    static func launch() -> MoneyStore {
        do {
            if let saved = try MoneySnapshot.read() {
                return MoneyStore(snapshot: saved)
            }
            return sample()
        } catch {
            let store = sample()
            store.recoveryRequired = true
            store.saveError = error.localizedDescription
            return store
        }
    }

    /// Never replace a failed read with sample data, even if a retry finds no file.
    func retryRecovery() {
        guard recoveryRequired else { return }
        do {
            guard let saved = try MoneySnapshot.read() else { return }
            apply(saved)
            now = .now
            recoveryRequired = false
            saveError = nil
        } catch {
            saveError = error.localizedDescription
        }
    }

    // MARK: Derived numbers

    var currencyCode: String { plan.currencyCode }

    var allowance: DailyAllowance {
        // Read every input first, even on a cache hit, so Observation still
        // tracks them and views update when they change.
        let (plan, payments, bills, now, calendar) = (self.plan, self.payments, self.bills, self.now, self.calendar)
        if let cached = allowanceCache, cached.revision == revision { return cached.value }
        let value = AllowanceCalculator.compute(plan: plan, payments: payments, bills: bills, now: now, calendar: calendar)
        allowanceCache = (revision, value)
        return value
    }

    var forecast: PaydayForecast {
        let (plan, payments, bills, now, calendar) = (self.plan, self.payments, self.bills, self.now, self.calendar)
        if let cached = forecastCache, cached.revision == revision { return cached.value }
        let value = PaydayForecast.compute(plan: plan, payments: payments, bills: bills, now: now, calendar: calendar)
        forecastCache = (revision, value)
        return value
    }

    var startOfToday: Date { calendar.startOfDay(for: now) }

    var daysUntilPayday: Int {
        AllowanceCalculator.daysLeft(from: startOfToday, to: plan.end, calendar: calendar)
    }

    /// Next three unpaid bills, soonest first.
    var upcomingBills: [Bill] {
        Array(bills.filter { !$0.isPaid && $0.dueDate >= startOfToday }.sorted { $0.dueDate < $1.dueDate }.prefix(3))
    }

    var billsThisPeriod: [Bill] {
        bills.filter { plan.contains($0.dueDate) }.sorted { $0.dueDate < $1.dueDate }
    }

    func todaysPayments(for filter: CardFilter) -> [Payment] {
        payments
            .filter { calendar.isDate($0.date, inSameDayAs: now) && filter.includes($0) }
            .sorted { $0.date > $1.date }
    }

    /// Bills due this period, in plan-currency minor units.
    var billsTotalThisPeriod: Int {
        billsThisPeriod.reduce(0) { $0 + $1.amount.minorUnits }
    }

    /// The most Plan's split can put aside: what isn't already billed or spent.
    var maxSetAside: Int {
        let everyday = payments.filter { plan.contains($0.date) && $0.isSpending && $0.isEveryday }.sum
        return max(0, plan.limit.minorUnits - billsTotalThisPeriod - everyday)
    }

    func spent(on category: SpendCategory) -> Int {
        payments.filter { plan.contains($0.date) && $0.isSpending && $0.category == category }.sum
    }

    func balance(of card: Card) -> Money {
        let movement = paymentMovements[card.id] ?? 0
        return Money(minorUnits: card.openingBalance + movement, currencyCode: card.currencyCode)
    }

    /// Each card's payments added up, in one pass over all payments rather than one
    /// pass per card. In the card's own currency (payments are typed in it).
    private var paymentMovements: [Card.ID: Int] {
        let payments = self.payments
        _ = self.cards
        if let cached = balancesCache, cached.revision == revision { return cached.value }
        var totals: [Card.ID: Int] = [:]
        for payment in payments {
            let signed = payment.kind == .moneyIn ? payment.amount.minorUnits : -payment.amount.minorUnits
            totals[payment.cardID, default: 0] += signed
        }
        balancesCache = (revision, totals)
        return totals
    }

    /// The stack's tiles: "All cards" first, then each card.
    /// The prototype adds only cards in the plan currency to "All cards";
    /// combined totals at today's rate need an exchange-rate service.
    var cardSummaries: [CardSummary] {
        var total = 0
        var convertedAny = false
        var missing = 0
        for card in cards {
            let balance = balance(of: card)
            if card.currencyCode == currencyCode {
                total += balance.minorUnits
            } else if let converted = toPlanCurrency(balance) {
                total += converted.minorUnits
                convertedAny = true
            } else {
                missing += 1
            }
        }
        let caption: String? = if missing > 0 {
            inflected("^[\(missing) card](inflect: true) waiting for rates")
        } else if convertedAny {
            String(localized: "All cards at today's rate")
        } else {
            nil
        }
        let all = CardSummary(id: .all, name: String(localized: "All cards"), balance: Money(minorUnits: total, currencyCode: currencyCode), tint: .ink, lastFour: nil, caption: caption)
        return [all] + cards.map { card in
            CardSummary(id: .card(card.id), name: card.name, balance: balance(of: card), tint: card.tint, lastFour: card.lastFour)
        }
    }

    func card(id: Card.ID) -> Card? {
        cards.first { $0.id == id }
    }

    /// History grouped by day, newest first, filtered by search text and kind.
    func daySections(matching search: String, tokens: [HistoryToken] = [], filter: HistoryFilter, range: HistoryDateRange? = nil) -> [DaySection] {
        let query = search.trimmingCharacters(in: .whitespaces)
        let matching = payments.filter { payment in
            guard filter.includes(payment), HistoryToken.matches(payment, all: tokens) else { return false }
            if let range, !range.contains(payment.date, calendar: calendar) { return false }
            guard !query.isEmpty else { return true }
            return payment.note.localizedStandardContains(query)
                || String(localized: payment.category.title).localizedStandardContains(query)
                || payment.amount.decimalValue.description.localizedStandardContains(query)
                || (card(id: payment.cardID)?.name.localizedStandardContains(query) ?? false)
        }
        let grouped = Dictionary(grouping: matching) { calendar.startOfDay(for: $0.date) }
        return grouped.keys.sorted(by: >).map { day in
            let items = (grouped[day] ?? []).sorted { $0.date > $1.date }
            let out = items.filter(\.isSpending).sum
            return DaySection(day: day, payments: items, totalOut: Money(minorUnits: out, currencyCode: currencyCode))
        }
    }

    /// Shown as soon as History's search opens: the most-used categories this
    /// period, then each card when there's more than one. Often the search ends here.
    func suggestedHistoryTokens(excluding chosen: [HistoryToken]) -> [HistoryToken] {
        let counts = Dictionary(grouping: payments.filter { plan.contains($0.date) && $0.isSpending }, by: \.category)
            .mapValues(\.count)
        let categories = counts.sorted { $0.value > $1.value }.prefix(4).map { HistoryToken.category($0.key) }
        let cardTokens = cards.count > 1 ? cards.map { HistoryToken.card($0.id, name: $0.name) } : []
        return (categories + cardTokens).filter { !chosen.contains($0) }
    }

    // MARK: Changes

    /// Inserts a new payment or replaces the one with the same id.
    func save(_ payment: Payment) {
        let payment = withPlanAmount(payment)
        if let index = payments.firstIndex(where: { $0.id == payment.id }) {
            payments[index] = payment
        } else {
            payments.append(payment)
            offerUndo(.saved(payment))
        }
        persist()
    }

    /// Removes a payment. Offers Undo unless the delete is itself an undo.
    func delete(_ payment: Payment, offersUndo: Bool = true) {
        payments.removeAll { $0.id == payment.id }
        var billPaidOn: Date?
        if let billID = payment.billID, let index = bills.firstIndex(where: { $0.id == billID }) {
            billPaidOn = bills[index].paidOn
            bills[index].paidOn = nil
        }
        if offersUndo {
            offerUndo(.deleted(payment, billPaidOn: billPaidOn))
        }
        persist()
    }

    /// Swipe right in History: copy a payment to now.
    func duplicate(_ payment: Payment) {
        let copy = Payment(
            kind: payment.kind,
            amount: payment.amount,
            planAmount: payment.planAmount,
            category: payment.category,
            cardID: payment.cardID,
            note: payment.note,
            date: now
        )
        save(copy)
    }

    /// Reverses the last save or delete: from the tab bar's Undo, or a shake.
    func undoLastChange() {
        guard let change = lastChange else { return }
        lastChange = nil
        undoTask?.cancel()
        switch change {
        case .saved(let payment):
            delete(payment, offersUndo: false)
        case .deleted(let payment, let billPaidOn):
            payments.append(payment)
            if let billID = payment.billID, let index = bills.firstIndex(where: { $0.id == billID }) {
                bills[index].paidOn = billPaidOn
            }
            persist()
        }
    }

    /// "Mark paid": records the bill's payment and marks it paid today.
    /// Plan's split: put money aside before payday. Clamped to what's free; 0 clears it.
    func setAside(_ minorUnits: Int) {
        let value = min(max(0, minorUnits), maxSetAside)
        plan.setAside = value == 0 ? nil : value
        save()
    }

    func markPaid(_ bill: Bill) {
        guard let index = bills.firstIndex(where: { $0.id == bill.id }), !bills[index].isPaid else { return }
        guard let cardID = cards.first?.id else { return }
        bills[index].paidOn = now
        let payment = Payment(amount: bill.amount, category: .bills, cardID: cardID, note: bill.name, date: now, billID: bill.id)
        payments.append(payment)
        persist()
    }

    /// "Save all": payments said out loud. Repeating ones also become bills,
    /// next due one period from now.
    func saveSpoken(_ items: [SpokenPayment], cardID: Card.ID) {
        for item in items {
            let amount = Money(minorUnits: item.minorUnits, currencyCode: currencyCode)
            payments.append(Payment(kind: item.kind, amount: amount, category: item.category, cardID: cardID, note: item.note, date: now))
            if let repeats = item.repeats, item.kind == .moneyOut {
                bills.append(Bill(name: item.note, amount: amount, dueDate: nextDueDate(after: now, repeats: repeats), repeats: repeats, systemImage: item.category.systemImage))
            }
        }
        persist()
    }

    func nextDueDate(after date: Date, repeats: Bill.Repeat) -> Date {
        let components: DateComponents = switch repeats {
        case .weekly: DateComponents(day: 7)
        case .everyTwoWeeks: DateComponents(day: 14)
        case .monthly: DateComponents(month: 1)
        case .everyThreeMonths: DateComponents(month: 3)
        case .yearly: DateComponents(year: 1)
        }
        return calendar.date(byAdding: components, to: date) ?? date
    }

    /// Siri / Shortcuts: a payment caught from Apple Pay waits in the Check list.
    func catchPayment(amount: Money, merchant: String) {
        guard let cardID = cards.first?.id else { return }
        let category = SpokenPaymentParser.guessCategory(for: merchant.lowercased())
        let duplicate = checkItems.contains { $0.amount == amount && $0.merchant == merchant }
            || payments.contains { $0.amount == amount && $0.note == merchant && calendar.isDate($0.date, inSameDayAs: now) }
        checkItems.append(CheckItem(amount: amount, merchant: merchant, source: .applePay, suggestedCategory: category, suggestedCardID: cardID, date: now, isMaybeDuplicate: duplicate))
        persist()
    }

    func addBill(_ bill: Bill) {
        bills.append(bill)
        persist()
    }

    // MARK: Check list

    func confirm(_ item: CheckItem) {
        checkItems.removeAll { $0.id == item.id }
        save(item.asPayment)
    }

    func reject(_ item: CheckItem) {
        checkItems.removeAll { $0.id == item.id }
        persist()
    }

    func confirmAll() {
        let items = checkItems
        checkItems.removeAll()
        for item in items {
            let payment = withPlanAmount(item.asPayment)
            if let index = payments.firstIndex(where: { $0.id == payment.id }) {
                payments[index] = payment
            } else {
                payments.append(payment)
            }
        }
        persist()
    }

    /// After "Fix it", drop the item if the edited payment was saved.
    func resolveIfSaved(_ item: CheckItem) {
        guard payments.contains(where: { $0.id == item.id }) else { return }
        checkItems.removeAll { $0.id == item.id }
        persist()
    }

    // MARK: Currencies

    /// Today's rate for combined totals. Same currency passes through.
    func toPlanCurrency(_ money: Money) -> Money? {
        money.currencyCode == currencyCode ? money : rates?.convert(money, to: currencyCode)
    }

    /// Fixes the plan-currency amount at the rate on the day it's saved, so past
    /// months never change. Keeps an existing rate when only the note changes.
    func withPlanAmount(_ payment: Payment) -> Payment {
        var payment = payment
        guard payment.amount.currencyCode != currencyCode else {
            payment.planAmount = payment.amount
            payment.planRate = nil
            return payment
        }
        if let rate = payment.planRate ?? rates?.rate(from: payment.amount.currencyCode, to: currencyCode) {
            payment.planRate = rate
            payment.planAmount = Money(major: payment.amount.decimalValue * rate, currencyCode: currencyCode)
        } else {
            payment.planAmount = .zero(currencyCode)
        }
        return payment
    }

    /// Rates matter only when some money isn't in the plan's currency.
    var needsRates: Bool {
        pendingConversionCount > 0 || cards.contains { $0.currencyCode != currencyCode }
    }

    var pendingConversionCount: Int {
        payments.count { $0.isConversionPending(planCurrency: currencyCode) }
    }

    /// Gets fresh rates (at most every 12 hours) and converts any payments that were waiting.
    /// False when a fetch was needed and failed.
    @discardableResult
    func refreshRates(force: Bool = false) async -> Bool {
        if !force, let rates, now.timeIntervalSince(rates.updatedAt) < RateTable.maxAge { return true }
        guard let fresh = try? await ExchangeRateService.fetch() else { return false }
        rates = fresh
        if pendingConversionCount > 0 {
            payments = payments.map { $0.isConversionPending(planCurrency: currencyCode) ? withPlanAmount($0) : $0 }
            persist()
        }
        return true
    }

    func post(_ notice: StatusNotice) {
        self.notice = notice
        noticeTask?.cancel()
        noticeTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(6))
            guard !Task.isCancelled else { return }
            self?.notice = nil
        }
    }

    func clearNotice() {
        noticeTask?.cancel()
        notice = nil
    }

    // MARK: Cards

    /// Adds a new card or replaces the one with the same id.
    func upsertCard(_ card: Card) {
        if let index = cards.firstIndex(where: { $0.id == card.id }) {
            cards[index] = card
        } else {
            cards.append(card)
        }
        persist()
    }

    /// Deletes a card and its payments. The last card can't be deleted.
    func deleteCard(id: Card.ID) {
        guard cards.count > 1 else { return }
        cards.removeAll { $0.id == id }
        payments.removeAll { $0.cardID == id }
        checkItems.removeAll { $0.suggestedCardID == id }
        persist()
    }

    // MARK: Debts and your total

    func upsertDebt(_ debt: Debt) {
        if let index = debts.firstIndex(where: { $0.id == debt.id }) {
            debts[index] = debt
        } else {
            debts.append(debt)
        }
        persist()
    }

    func settle(_ debt: Debt) {
        guard let index = debts.firstIndex(where: { $0.id == debt.id }) else { return }
        debts[index].settledOn = now
        persist()
    }

    func deleteDebt(_ debt: Debt) {
        debts.removeAll { $0.id == debt.id }
        persist()
    }

    func upsertThing(_ thing: OwnedThing) {
        if let index = things.firstIndex(where: { $0.id == thing.id }) {
            things[index] = thing
        } else {
            things.append(thing)
        }
        persist()
    }

    func deleteThing(_ thing: OwnedThing) {
        things.removeAll { $0.id == thing.id }
        persist()
    }

    func openDebtsTotal(_ direction: Debt.Direction) -> Money {
        let total = debts
            .filter { $0.isOpen && $0.direction == direction }
            .reduce(0) { $0 + (toPlanCurrency($1.amount)?.minorUnits ?? 0) }
        return Money(minorUnits: total, currencyCode: currencyCode)
    }

    var netWorth: NetWorth {
        NetWorth.compute(cardBalances: cards.map(balance(of:)), things: things, debts: debts, currencyCode: currencyCode) { money in
            rates?.convert(money, to: currencyCode)
        }
    }

    // MARK: Import

    /// Adds imported payments to a card, skipping ones that look like copies
    /// (same day, amount and note). Returns how many were added.
    @discardableResult
    func importPayments(_ rows: [ImportedRow], into cardID: Card.ID) -> Int {
        guard let card = card(id: cardID) else { return 0 }
        var added = 0
        for row in rows where !isLikelyCopy(row, cardID: cardID) {
            let sourceCode = row.currencyCode ?? currencyCode
            // Card balances use the card's own units. Never assign foreign units to it.
            guard sourceCode == card.currencyCode else { continue }
            let money = Money(minorUnits: row.minorUnits, currencyCode: sourceCode)
            let kind: Payment.Kind = row.isMoneyIn ? .moneyIn : .moneyOut
            payments.append(withPlanAmount(Payment(
                kind: kind,
                amount: money,
                category: kind == .moneyIn ? .income : row.category,
                cardID: cardID,
                note: row.note,
                date: row.date
            )))
            added += 1
        }
        persist()
        return added
    }

    func isLikelyCopy(_ row: ImportedRow, cardID: Card.ID? = nil) -> Bool {
        payments.contains { payment in
            calendar.isDate(payment.date, inSameDayAs: row.date)
                && (cardID == nil || payment.cardID == cardID)
                && payment.kind == (row.isMoneyIn ? .moneyIn : .moneyOut)
                && payment.amount.currencyCode == (row.currencyCode ?? currencyCode)
                && payment.amount.minorUnits == row.minorUnits
                && payment.note.localizedCaseInsensitiveCompare(row.note) == .orderedSame
        }
    }

    // MARK: Setup

    /// Replaces everything with the plan built in onboarding.
    func start(with plan: SpendingPlan, bills: [Bill], card: Card) {
        undoTask?.cancel()
        lastChange = nil
        self.plan = plan
        self.bills = bills
        cards = [card]
        payments = []
        checkItems = []
        debts = []
        things = []
        persist()
    }

    func loadSample() {
        let sample = MoneyStore.sampleSnapshot(now: now, calendar: calendar)
        apply(sample)
        persist()
    }

    /// Removes the saved file first; if that fails nothing in memory changes, so the
    /// caller can say so honestly instead of showing "Deleted".
    func deleteAll() throws {
        guard !recoveryRequired else { throw CocoaError(.fileReadUnknown) }
        try MoneySnapshot.deleteSaved()
        apply(MoneyStore.sampleSnapshot(now: now, calendar: calendar))
    }

    // MARK: Persistence

    var snapshot: MoneySnapshot {
        MoneySnapshot(cards: cards, payments: payments, bills: bills, plan: plan, checkItems: checkItems, debts: debts, things: things)
    }

    func save() {
        persist()
    }

    func persist() {
        guard !recoveryRequired else { return }
        do {
            try snapshot.save()
            saveError = nil
            publishWidgetSnapshot()
            if self === MoneyStore.shared {
                // A paid bill or a new payment changes tomorrow's reminders.
                Task { await Reminders.reschedule(for: self) }
            }
            if sharing.isActive {
                Task { await syncSharedPlan() }
            }
        } catch {
            saveError = error.localizedDescription
        }
    }

    private func apply(_ snapshot: MoneySnapshot) {
        // Undo belongs to the old dataset and must not resurrect its records.
        undoTask?.cancel()
        lastChange = nil
        cards = snapshot.cards
        payments = snapshot.payments
        bills = snapshot.bills
        plan = snapshot.plan
        checkItems = snapshot.checkItems
        debts = snapshot.debts
        things = snapshot.things
    }

    private func offerUndo(_ change: UndoableChange) {
        lastChange = change
        undoTask?.cancel()
        undoTask = Task { [weak self] in
            try? await Task.sleep(for: Metrics.undoWindow)
            guard !Task.isCancelled else { return }
            self?.lastChange = nil
        }
    }
}
