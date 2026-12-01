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
    /// Pay cycles that have closed, oldest first.
    var archivedCycles: [CycleSummary] { didSet { revision &+= 1 } }
    /// A cycle closed and nobody has seen how it went yet. Today shows it once.
    var unseenCycleSummary: CycleSummary?
    /// The card bills and caught payments come out of.
    var defaultCardID: Card.ID? { didSet { revision &+= 1 } }
    /// Today's exchange rates (cached on disk; refreshed when the app opens).
    var rates: RateTable?

    /// Set when saved data was there and could not be read. The unreadable file is
    /// kept, never overwritten, and the app starts empty rather than pretending.
    private(set) var loadFailure: LoadFailure?

    struct LoadFailure: Equatable, Sendable {
        var reason: String
        /// The name the unreadable file was kept under, when it could be kept.
        var keptAs: String?
        /// The file is newer than this build rather than broken: updating opens it.
        var needsNewerApp = false
    }

    /// Counts changes so a queued write can tell whether it is still the newest.
    @ObservationIgnored private var writeSequence = 0
    /// Set when the saved file was written by a newer version of the app. Nothing
    /// is written while it is on, so a downgrade can't truncate newer records.
    private(set) var isWriteBlocked = false

    /// The last save or delete, while its Undo is still offered.
    private(set) var lastChange: UndoableChange?
    /// Set when saving to disk fails, so the UI can say so.
    var saveError: String?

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
    @ObservationIgnored private var searchIndexCache: (revision: Int, value: [IndexedPayment])?
    @ObservationIgnored private var daySectionsCache: (key: DaySectionsKey, value: [DaySection])?
    @ObservationIgnored private var suggestionsCache: (revision: Int, chosen: [HistoryToken], value: [HistoryToken])?
    @ObservationIgnored private var dayTotalsCache: (revision: Int, value: [Date: Money])?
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
        archivedCycles = snapshot.archivedCycles
        unseenCycleSummary = snapshot.unseenCycleSummary
        defaultCardID = snapshot.defaultCardID
        rates = ExchangeRateService.cached()
        sharing = SharedPlanService()
        self.now = now
        self.calendar = calendar
    }

    /// The app's one store. Siri and Shortcuts intents run in the app process
    /// and use the same instance, so the screen updates as they save.
    static let shared = MoneyStore.launch()

    /// Saved data if there is any, the sample month on a first run, and an empty
    /// store when a file was there but could not be read.
    ///
    /// A file that fails to open is never treated as a first run. Doing that
    /// replaces someone's records with invented ones and then saves over the
    /// original. The unreadable file is kept aside and onboarding starts again.
    static func launch(now: Date = .now, calendar: Calendar = .current) -> MoneyStore {
        switch MoneySnapshot.load() {
        case .loaded(let saved):
            // Rolling here would re-enter `shared`'s own initialisation, because
            // `persist()` reads it. The app rolls on its first task instead.
            return MoneyStore(snapshot: saved, now: now, calendar: calendar)
        case .empty:
            return sample(now: now, calendar: calendar)
        case .tooNew(let version):
            // Their records are fine; this build is too old to read them. Start
            // empty, say so, and write nothing until they decide.
            let currency = Locale.current.currency?.identifier ?? "USD"
            let store = MoneyStore(
                snapshot: .empty(currencyCode: currency, now: now, calendar: calendar),
                now: now,
                calendar: calendar
            )
            store.loadFailure = LoadFailure(
                reason: String(localized: "It was saved by a newer version of Money (file version \(version))."),
                keptAs: nil,
                needsNewerApp: true
            )
            store.isWriteBlocked = true
            UserDefaults.standard.set(false, forKey: "hasFinishedOnboarding")
            return store
        case .damaged(let reason, let keptAs):
            let currency = Locale.current.currency?.identifier ?? "USD"
            let store = MoneyStore(
                snapshot: .empty(currencyCode: currency, now: now, calendar: calendar),
                now: now,
                calendar: calendar
            )
            store.loadFailure = LoadFailure(reason: reason, keptAs: keptAs)
            // There is nothing to show, so the app has to be set up again.
            UserDefaults.standard.set(false, forKey: "hasFinishedOnboarding")
            return store
        }
    }

    func clearLoadFailure() {
        loadFailure = nil
    }

    /// Gives up on a file this build can't read and starts again. The only way
    /// past a blocked write, and it is the person's call, not the app's.
    func startFresh() throws {
        try deleteAll()
        isWriteBlocked = false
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
        guard unseenCycleSummary != nil else { return }
        unseenCycleSummary = nil
        persist()
    }

    /// L is derived, not typed: the cash this cycle opened with plus money that has
    /// arrived since. Run before every save so no path can leave it stale.
    private func syncDerivedLimit() {
        guard let derived = CycleRoller.limit(for: plan, payments: payments, cards: cards) else { return }
        guard derived != plan.limit else { return }
        plan.limit = derived
    }

    /// Money that can be spent right now, across the cards that are lived on,
    /// in the plan's currency.
    var spendableCash: Money {
        let currencyCode = self.currencyCode
        let rates = self.rates
        let tomorrow = calendar.date(byAdding: .day, value: 1, to: startOfToday) ?? now
        let value = CycleRoller.spendableCash(
            at: tomorrow,
            cards: cards,
            payments: payments,
            currencyCode: currencyCode,
            convert: { rates?.convert($0, to: currencyCode) }
        )
        return Money(minorUnits: value, currencyCode: currencyCode)
    }

    // MARK: Derived numbers

    var currencyCode: String { plan.currencyCode }

    /// The card bills and caught payments come out of: the chosen one, else the
    /// first card that is actually lived on, else the first card there is.
    var defaultCard: Card? {
        if let defaultCardID, let chosen = card(id: defaultCardID) { return chosen }
        return cards.first(where: \.isSpendable) ?? cards.first
    }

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
        billsThisPeriod.map(\.amount.minorUnits).clampedSum
    }

    /// The most Plan's split can put aside: what isn't already billed or spent.
    var maxSetAside: Int {
        let everyday = payments.filter { plan.contains($0.date) && $0.isSpending && $0.isEveryday }.sum
        return max(0, plan.limit.minorUnits.subtractingClamped(billsTotalThisPeriod).subtractingClamped(everyday))
    }

    func spent(on category: SpendCategory) -> Int {
        payments.filter { plan.contains($0.date) && $0.isSpending && $0.category == category }.sum
    }

    func balance(of card: Card) -> Money {
        let movement = paymentMovements[card.id] ?? 0
        return Money(minorUnits: card.openingBalance.addingClamped(movement), currencyCode: card.currencyCode)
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
            totals[payment.cardID] = (totals[payment.cardID] ?? 0).addingClamped(signed)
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
        for card in cards where card.isSpendable {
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
        let trackedCount = cards.count { !$0.isSpendable }
        let owingCount = cards.count { $0.isSpendable && balance(of: $0).isNegative }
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
                caption: cardCaption(for: card)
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

    /// A payment with everything History searches folded into one string: the
    /// note, what it was for, the amount as it was typed, and the card's name.
    struct IndexedPayment {
        let payment: Payment
        let key: String
    }

    private struct DaySectionsKey: Equatable {
        var revision: Int
        var query: String
        var tokens: [HistoryToken]
        var filter: HistoryFilter
        var range: HistoryDateRange?
    }

    /// The search index, rebuilt when the data changes rather than when someone
    /// types — and only ever asked for while a search is running, because folding
    /// ten thousand strings is not worth doing for a screen nobody searched.
    ///
    /// Searching used to redo all of this per payment per character: a
    /// localisation lookup for the category, a `Decimal` turned into a string, a
    /// linear scan of the cards, and four locale-aware comparisons. At ten
    /// thousand payments that was 224 ms a keystroke, against an 8 ms frame.
    private var indexedPayments: [IndexedPayment] {
        // Read the inputs before the cache hit, so Observation still tracks them.
        let (payments, cards) = (self.payments, self.cards)
        if let cached = searchIndexCache, cached.revision == revision { return cached.value }

        var cardNames: [Card.ID: String] = [:]
        for card in cards { cardNames[card.id] = card.name }
        // A dozen categories, not ten thousand: look each title up once.
        var categoryTitles: [SpendCategory: String] = [:]

        var value: [IndexedPayment] = []
        value.reserveCapacity(payments.count)
        for payment in payments {
            let title: String
            if let known = categoryTitles[payment.category] {
                title = known
            } else {
                title = String(localized: payment.category.title)
                categoryTitles[payment.category] = title
            }
            // A separator no one can type, so a match can't span two fields.
            let parts = [payment.note, title, payment.amount.decimalValue.description, cardNames[payment.cardID] ?? ""]
            value.append(IndexedPayment(payment: payment, key: Self.folded(parts.joined(separator: "\u{1F}"))))
        }
        searchIndexCache = (revision, value)
        return value
    }

    /// Case, accents and width set aside, as `localizedStandardContains` does,
    /// but once per payment instead of once per comparison.
    static func folded(_ text: String) -> String {
        text.folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: .current)
    }

    /// History grouped by day, newest first, filtered by search text and kind.
    func daySections(matching search: String, tokens: [HistoryToken] = [], filter: HistoryFilter, range: HistoryDateRange? = nil) -> [DaySection] {
        let query = search.trimmingCharacters(in: .whitespaces)
        let payments = self.payments
        let key = DaySectionsKey(revision: revision, query: query, tokens: tokens, filter: filter, range: range)
        // The body runs this again on every pass, with the same arguments.
        if let cached = daySectionsCache, cached.key == key { return cached.value }

        func passesFilters(_ payment: Payment) -> Bool {
            guard filter.includes(payment), HistoryToken.matches(payment, all: tokens) else { return false }
            return range?.contains(payment.date, calendar: calendar) ?? true
        }

        let matching: [Payment]
        if query.isEmpty {
            // Nothing is being searched, so the search index isn't needed. Building
            // it here charged every saved payment for a search nobody ran: it took
            // the first draw after a change from 42 ms to 142 ms.
            matching = payments.filter(passesFilters)
        } else {
            let folded = Self.folded(query)
            matching = indexedPayments.compactMap { item in
                guard passesFilters(item.payment) else { return nil }
                return item.key.contains(folded) ? item.payment : nil
            }
        }
        let grouped = Dictionary(grouping: matching) { calendar.startOfDay(for: $0.date) }
        let sections = grouped.keys.sorted(by: >).map { day in
            let items = (grouped[day] ?? []).sorted { $0.date > $1.date }
            let out = items.filter(\.isSpending).sum
            return DaySection(day: day, payments: items, totalOut: Money(minorUnits: out, currencyCode: currencyCode))
        }
        daySectionsCache = (key, sections)
        return sections
    }

    /// Cached day totals keep the calendar strip independent of search and scroll state.
    var historySpendingByDay: [Date: Money] {
        let (payments, calendar, currencyCode) = (self.payments, self.calendar, self.currencyCode)
        if let cached = dayTotalsCache, cached.revision == revision { return cached.value }
        let grouped = Dictionary(grouping: payments.filter(\.isSpending)) { calendar.startOfDay(for: $0.date) }
        let value = grouped.mapValues { Money(minorUnits: $0.sum, currencyCode: currencyCode) }
        dayTotalsCache = (revision, value)
        return value
    }

    /// Shown as soon as History's search opens: the most-used categories this
    /// period, then each card when there's more than one. Often the search ends here.
    func suggestedHistoryTokens(excluding chosen: [HistoryToken]) -> [HistoryToken] {
        let (payments, plan, cards) = (self.payments, self.plan, self.cards)
        if let cached = suggestionsCache, cached.revision == revision, cached.chosen == chosen {
            return cached.value
        }
        let counts = Dictionary(grouping: payments.filter { plan.contains($0.date) && $0.isSpending }, by: \.category)
            .mapValues(\.count)
        let categories = counts.sorted { $0.value > $1.value }.prefix(4).map { HistoryToken.category($0.key) }
        let cardTokens = cards.count > 1 ? cards.map { HistoryToken.card($0.id, name: $0.name) } : []
        let value = (categories + cardTokens).filter { !chosen.contains($0) }
        suggestionsCache = (revision, chosen, value)
        return value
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
        guard let cardID = defaultCard?.id else { return }
        bills[index].paidOn = now
        let payment = Payment(amount: bill.amount, category: .bills, cardID: cardID, note: bill.name, date: now, billID: bill.id)
        payments.append(payment)
        persist()
    }

    /// "Save all": payments said out loud. Repeating ones also become bills,
    /// next due one period from now.
    func saveSpoken(_ items: [SpokenPayment], cardID: Card.ID) {
        // Said out loud, an amount is in the currency of the card it goes on.
        let code = card(id: cardID)?.currencyCode ?? currencyCode
        for item in items {
            let amount = Money(minorUnits: item.minorUnits, currencyCode: code)
            payments.append(withPlanAmount(Payment(kind: item.kind, amount: amount, category: item.category, cardID: cardID, note: item.note, date: now)))
            if let repeats = item.repeats, item.kind == .moneyOut {
                bills.append(Bill(name: item.note, amount: amount, dueDate: nextDueDate(after: now, repeats: repeats), repeats: repeats, systemImage: item.category.systemImage))
            }
        }
        persist()
    }

    func nextDueDate(after date: Date, repeats: Bill.Repeat) -> Date {
        CycleRoller.nextDueDate(after: date, repeats: repeats, calendar: calendar)
    }

    /// Siri / Shortcuts: a payment caught from Apple Pay waits in the Check list.
    func catchPayment(amount: Money, merchant: String) {
        guard let cardID = defaultCard?.id else { return }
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
        payments.append(contentsOf: items.map(\.asPayment))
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
        refreshOpeningCash()
        persist()
    }

    /// Deletes a card and its payments. The last card can't be deleted.
    func deleteCard(id: Card.ID) {
        guard cards.count > 1 else { return }
        cards.removeAll { $0.id == id }
        payments.removeAll { $0.cardID == id }
        checkItems.removeAll { $0.suggestedCardID == id }
        if defaultCardID == id { defaultCardID = nil }
        refreshOpeningCash()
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
        // Rows are read in the card's own currency: a statement from a dollar card
        // holds dollars, whatever the plan is in. Stamping the plan's currency on
        // them corrupts the card's balance and misreads the decimals.
        let code = card(id: cardID)?.currencyCode ?? currencyCode
        var added = 0
        // A file that names its own currency is read in that currency, so a row
        // in another one can't go on this card without mixing two currencies
        // into one balance. `importable(_:onto:)` is what the sheet counts.
        for row in rows where importable(row, onto: code) && !isLikelyCopy(row, currencyCode: code) {
            let money = Money(minorUnits: row.minorUnits, currencyCode: code)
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

    /// Whether a row belongs on a card in `code`. A row with no currency of its
    /// own takes the card's; one that names a different currency does not fit.
    func importable(_ row: ImportedRow, onto code: String) -> Bool {
        guard let rowCode = row.currencyCode, !rowCode.isEmpty else { return true }
        return rowCode.caseInsensitiveCompare(code) == .orderedSame
    }

    func isLikelyCopy(_ row: ImportedRow, currencyCode code: String? = nil) -> Bool {
        let code = code ?? currencyCode
        return payments.contains { payment in
            calendar.isDate(payment.date, inSameDayAs: row.date)
                && payment.amount.currencyCode == code
                && payment.amount.minorUnits == row.minorUnits
                && payment.note.localizedCaseInsensitiveCompare(row.note) == .orderedSame
        }
    }

    // MARK: Setup

    /// Replaces everything with the plan built in onboarding.
    func start(with plan: SpendingPlan, bills: [Bill], card: Card) {
        var plan = plan
        // The cycle opens with the cash that is on the card, and the rhythm is
        // what makes the next cycle open by itself.
        if plan.cycleOpeningCash == nil {
            plan.cycleOpeningCash = card.isSpendable ? max(0, plan.limit.minorUnits) : 0
        }
        if plan.rhythm == nil {
            plan.rhythm = PayRhythm.inferred(fromDays: plan.days(calendar: calendar))
        }
        self.plan = plan
        self.bills = bills
        cards = [card]
        defaultCardID = card.id
        payments = []
        checkItems = []
        debts = []
        things = []
        archivedCycles = []
        unseenCycleSummary = nil
        loadFailure = nil
        persist()
    }

    /// Changes the pay cycle from Settings: a new payday, a different rhythm, or
    /// cards moving in and out of the daily number.
    func updatePlan(payday: Date, rhythm: PayRhythm) {
        let end = max(calendar.startOfDay(for: payday), calendar.date(byAdding: .day, value: 1, to: startOfToday) ?? startOfToday)
        plan.end = end
        plan.rhythm = rhythm
        refreshOpeningCash()
        // A shorter cycle can leave less room than is already put aside.
        let clamped = min(plan.setAside ?? 0, maxSetAside)
        plan.setAside = clamped == 0 ? nil : clamped
        persist()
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

    func setSpendable(_ isSpendable: Bool, forCardID id: Card.ID) {
        guard let index = cards.firstIndex(where: { $0.id == id }) else { return }
        guard cards[index].isSpendable != isSpendable else { return }
        cards[index].isSpendable = isSpendable
        refreshOpeningCash()
        persist()
    }

    func loadSample() {
        let sample = MoneyStore.sampleSnapshot(now: now, calendar: calendar)
        apply(sample)
        persist()
    }

    /// Removes the saved file first; if that fails nothing in memory changes, so the
    /// caller can say so honestly instead of showing "Deleted".
    ///
    /// What is left is empty. Loading the sample month here means someone who asked
    /// to erase their records is handed invented ones that look like theirs.
    func deleteAll() throws {
        try MoneySnapshot.deleteSaved()
        apply(.empty(currencyCode: currencyCode, now: now, calendar: calendar))
        loadFailure = nil
        isWriteBlocked = false
        UserDefaults.standard.set(false, forKey: "hasFinishedOnboarding")
    }

    // MARK: Persistence

    var snapshot: MoneySnapshot {
        MoneySnapshot(
            cards: cards,
            payments: payments,
            bills: bills,
            plan: plan,
            checkItems: checkItems,
            debts: debts,
            things: things,
            archivedCycles: archivedCycles,
            unseenCycleSummary: unseenCycleSummary,
            defaultCardID: defaultCardID
        )
    }

    /// Writes now, on this actor, and waits for it.
    ///
    /// For the moment the app is put in the background: a queued write may not
    /// get a chance to run before the process is suspended, and the point of
    /// writing at all is that it survives that.
    func save() {
        persist()
        flush()
    }

    func persist() {
        syncDerivedLimit()
        guard !isWriteBlocked else { return }
        publishWidgetSnapshot()
        if self === MoneyStore.shared {
            // A paid bill or a new payment changes tomorrow's reminders.
            Task { await Reminders.reschedule(for: self) }
        }
        if sharing.isActive {
            Task { await syncSharedPlan() }
        }
        enqueueWrite()
    }

    /// Hands the file to `SnapshotWriter` and lets the main actor carry on.
    private func enqueueWrite() {
        writeSequence += 1
        let sequence = writeSequence
        Task { @MainActor [weak self] in
            // Another change landed while this was waiting; that one will write.
            guard let self, sequence == self.writeSequence else { return }
            do {
                try await SnapshotWriter.shared.write(self.snapshot, sequence: sequence)
                self.saveError = nil
            } catch {
                self.saveError = error.localizedDescription
            }
        }
    }

    private func flush() {
        guard !isWriteBlocked else { return }
        writeSequence += 1
        let sequence = writeSequence
        do {
            try snapshot.save()
            saveError = nil
            Task { await SnapshotWriter.shared.recordDirectWrite(sequence: sequence) }
        } catch {
            saveError = error.localizedDescription
        }
    }

    private func apply(_ snapshot: MoneySnapshot) {
        cards = snapshot.cards
        payments = snapshot.payments
        bills = snapshot.bills
        plan = snapshot.plan
        checkItems = snapshot.checkItems
        debts = snapshot.debts
        things = snapshot.things
        archivedCycles = snapshot.archivedCycles
        unseenCycleSummary = snapshot.unseenCycleSummary
        defaultCardID = snapshot.defaultCardID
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
