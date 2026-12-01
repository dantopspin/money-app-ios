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
    @ObservationIgnored private var pendingWrite: Task<Void, Never>?
    @ObservationIgnored private let writer: SnapshotWriter?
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

    /// Why the last `save` refused, so the sheet that asked can say so: a notice
    /// would show behind it.
    @ObservationIgnored private(set) var saveProblem: PaymentProblem?
    /// A queued change was replaced by a durable write before it could ask for a sync.
    @ObservationIgnored private(set) var hasUnsyncedWrite = false

    init(snapshot: MoneySnapshot, now: Date = .now, calendar: Calendar = .current, writer: SnapshotWriter? = nil, sharing: SharedPlanService? = nil) {
        self.writer = writer
        cards = snapshot.cards
        payments = snapshot.payments
        bills = CycleRoller.materialize(snapshot.bills, before: snapshot.plan.end, calendar: calendar)
        plan = snapshot.plan
        checkItems = snapshot.checkItems
        debts = snapshot.debts
        things = snapshot.things
        archivedCycles = snapshot.archivedCycles
        unseenCycleSummary = snapshot.unseenCycleSummary
        defaultCardID = snapshot.defaultCardID
        rates = ExchangeRateService.cached()
        self.sharing = sharing ?? SharedPlanService()
        self.now = now
        self.calendar = calendar
        valueBills()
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
            return MoneyStore(snapshot: saved, now: now, calendar: calendar, writer: .shared)
        case .empty:
            return MoneyStore(snapshot: sampleSnapshot(now: now, calendar: calendar), now: now, calendar: calendar, writer: .shared)
        case .tooNew(let version):
            // Their records are fine; this build is too old to read them. Start
            // empty, say so, and write nothing until they decide.
            let currency = Locale.current.currency?.identifier ?? "USD"
            let store = MoneyStore(
                snapshot: .empty(currencyCode: currency, now: now, calendar: calendar),
                now: now,
                calendar: calendar,
                writer: .shared
            )
            store.loadFailure = LoadFailure(
                reason: String(localized: "It was saved by a newer version of Money (file version \(version))."),
                keptAs: nil,
                needsNewerApp: true
            )
            store.isWriteBlocked = true
            return store
        case .damaged(let reason, let keptAs):
            let currency = Locale.current.currency?.identifier ?? "USD"
            let store = MoneyStore(
                snapshot: .empty(currencyCode: currency, now: now, calendar: calendar),
                now: now,
                calendar: calendar,
                writer: .shared
            )
            store.loadFailure = LoadFailure(reason: reason, keptAs: keptAs)
            store.isWriteBlocked = true
            return store
        }
    }

    func clearLoadFailure() {
        guard !isWriteBlocked else { return }
        loadFailure = nil
    }

    /// Re-read after protected storage becomes available. Never accept a missing
    /// file as recovery if we already knew that records existed.
    func retryLoad() {
        guard isWriteBlocked else { return }
        switch MoneySnapshot.load() {
        case .loaded(let saved):
            apply(saved)
            loadFailure = nil
            isWriteBlocked = false
            saveError = nil
        default: break
        }
    }

    /// Gives up on a file this build can't read and starts again. The only way
    /// past a blocked write, and it is the person's call, not the app's.
    func startFresh() throws {
        try deleteAll(leavingShare: true)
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
        guard !isWriteBlocked else { return false }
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
        Array(bills.filter { !$0.isPaid }.sorted { $0.dueDate < $1.dueDate }.prefix(3))
    }

    var billsThisPeriod: [Bill] {
        bills.filter { $0.dueDate < plan.end && (!$0.isPaid || plan.contains($0.dueDate) || $0.paidOn.map { plan.contains($0) } == true) }.sorted { $0.dueDate < $1.dueDate }
    }

    func todaysPayments(for filter: CardFilter) -> [Payment] {
        payments
            .filter { calendar.isDate($0.date, inSameDayAs: now) && filter.includes($0) }
            .sorted { $0.date > $1.date }
    }

    /// Bills due this period, in plan-currency minor units.
    var billsTotalThisPeriod: Int {
        billsThisPeriod.map { $0.reservedUnits(in: currencyCode) }.clampedSum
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
            let parts = [
                payment.note,
                title,
                payment.amount.decimalValue.description,
                cardNames[payment.cardID] ?? "",
                // A transfer is findable by the card it went to, not just the
                // one it left. This was a fifth comparison per payment per
                // keystroke on the scan the index replaced.
                payment.destinationCardID.flatMap { cardNames[$0] } ?? "",
            ]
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
    @discardableResult
    func save(_ payment: Payment) -> Bool {
        saveProblem = isWriteBlocked ? .unavailable : .cardOrCurrency
        guard var payment = validatedPayment(payment) else { return false }
        let old = payments.first(where: { $0.id == payment.id })
        if let old {
            if old.addedBy != nil { saveProblem = .addedBySomeoneElse; return false }
            if (old.kind == .move) != (payment.kind == .move) { saveProblem = .changesKind; return false }
        }
        // A linked payment settles a specific obligation. A generic edit
        // must not change its amount, direction or identity behind that bill.
        if old?.billID != payment.billID { saveProblem = .settlesBill; return false }
        if let billID = payment.billID {
            guard let old, payment.kind == .moneyOut else { saveProblem = .settlesBill; return false }
            // Only the payment that marks the bill paid is tied to it. One from a
            // cycle that closed before occurrences existed edits like any other.
            if let billIndex = bills.firstIndex(where: { $0.id == billID && $0.paidOn == old.date }) {
                guard payment.amount == old.amount else { saveProblem = .settlesBill; return false }
                guard payment.date == old.date || payment.date <= now else { saveProblem = .billPaidInFuture; return false }
                bills[billIndex].paidOn = payment.date
            }
        }
        if let old = payments.first(where: { $0.id == payment.id }), old.amount.currencyCode == payment.amount.currencyCode, old.planAmount.currencyCode == currencyCode, old.date == payment.date {
            payment.planRate = old.planRate
            payment.addedBy = old.addedBy
        }
        if payment.kind == .move {
            guard let valued = valuedTransfer(payment, previous: payments.first { $0.id == payment.id }) else {
                saveProblem = .needsRate
                post(.paymentNeedsMatchingCard)
                return false
            }
            payment = valued
        } else {
            payment = withPlanAmount(payment)
        }
        if let index = payments.firstIndex(where: { $0.id == payment.id }) {
            payments[index] = payment
        } else {
            payments.append(payment)
            offerUndo(.saved(payment))
        }
        saveProblem = nil
        persist()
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
    private func validatedPayment(_ payment: Payment) -> Payment? {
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

    /// Removes a payment. Offers Undo unless the delete is itself an undo.
    func delete(_ payment: Payment, offersUndo: Bool = true) {
        guard !isWriteBlocked, let payment = payments.first(where: { $0.id == payment.id }), payment.addedBy == nil else { return }
        payments.removeAll { $0.id == payment.id }
        var billPaidOn: Date?
        if let billID = payment.billID, let index = bills.firstIndex(where: { $0.id == billID && $0.paidOn == payment.date }) {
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
            date: now,
            destinationCardID: payment.destinationCardID,
            destinationAmount: payment.destinationAmount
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
            let legacyMove = payment.kind == .move && payment.destinationCardID == nil && payment.destinationAmount == nil
            guard !isWriteBlocked, (legacyMove ? card(id: payment.cardID)?.currencyCode == payment.amount.currencyCode : validatedPayment(payment) != nil), !payments.contains(where: { $0.id == payment.id }) else { return }
            if let billID = payment.billID, billPaidOn != nil {
                guard bills.contains(where: { $0.id == billID && !$0.isPaid }),
                      !payments.contains(where: { $0.billID == billID }) else { return }
            }
            payments.append(payment)
            if let billPaidOn, let billID = payment.billID, let index = bills.firstIndex(where: { $0.id == billID && $0.paidOn == nil }) {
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

    /// The occurrence kept beyond payday is shown, but belongs to the next cycle.
    func canMarkPaid(_ bill: Bill) -> Bool {
        !bill.isPaid && bill.dueDate < plan.end
    }

    @discardableResult
    func markPaid(_ bill: Bill) -> Bool {
        guard let index = bills.firstIndex(where: { $0.id == bill.id }), !bills[index].isPaid, bills[index].dueDate < plan.end else { return false }
        let current = bills[index]
        guard let cardID = (defaultCard.flatMap { $0.currencyCode == current.amount.currencyCode ? $0 : nil } ?? cards.first(where: { $0.currencyCode == current.amount.currencyCode }))?.id else { post(.paymentNeedsMatchingCard); return false }
        let payment = Payment(amount: current.amount, category: .bills, cardID: cardID, note: current.name, date: now, billID: current.id)
        guard validatedPayment(payment) != nil else { return false }
        bills[index].paidOn = now
        payments.append(withPlanAmount(payment))
        persist()
        return true
    }

    /// "Save all": payments said out loud. Repeating ones also become bills,
    /// next due one period from now.
    @discardableResult
    func saveSpoken(_ items: [SpokenPayment], cardID: Card.ID) -> Bool {
        // Said out loud, an amount is in the currency of the card it goes on.
        guard !isWriteBlocked, let code = card(id: cardID)?.currencyCode, !items.isEmpty,
              items.allSatisfy({ $0.minorUnits > 0 && $0.kind != .move }),
              items.allSatisfy({ item in
                  item.repeats == nil || item.kind != .moneyOut || toPlanCurrency(Money(minorUnits: item.minorUnits, currencyCode: code)) != nil
              })
        else { post(.paymentNeedsMatchingCard); return false }
        for item in items {
            let amount = Money(minorUnits: item.minorUnits, currencyCode: code)
            payments.append(withPlanAmount(Payment(kind: item.kind, amount: amount, category: item.category, cardID: cardID, note: item.note, date: now)))
            if let repeats = item.repeats, item.kind == .moneyOut {
                var bill = Bill(name: item.note, amount: amount, dueDate: nextDueDate(after: now, repeats: repeats), repeats: repeats, systemImage: item.category.systemImage)
                bill.planValuation = toPlanCurrency(amount)
                bills.append(bill)
            }
        }
        persist()
        return true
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

    @discardableResult
    func addBill(_ bill: Bill) -> Bool {
        guard !isWriteBlocked, bill.amount.minorUnits > 0, let value = toPlanCurrency(bill.amount) else { return false }
        var bill = bill
        bill.planValuation = value
        bills.append(bill)
        persist()
        return true
    }

    /// Close only future unpaid occurrences. Overdue and paid records survive.
    func stopBillSeries(_ bill: Bill) -> Bool {
        guard !isWriteBlocked, bills.contains(where: { $0.recurringID == bill.recurringID && $0.seriesClosed != true }) else { return false }
        let series = bill.recurringID
        bills.removeAll { $0.recurringID == series && !$0.isPaid && $0.dueDate >= startOfToday }
        for index in bills.indices where bills[index].recurringID == series {
            bills[index].seriesClosed = true
        }
        persist()
        return true
    }

    private func isOpenAndUpcoming(_ bill: Bill) -> Bool {
        !bill.isPaid && bill.dueDate >= startOfToday
    }

    /// Where an edit to this bill's schedule starts: the bill itself while it is
    /// still to come, else the next one that is. Never the date of a bill already
    /// paid or overdue: those stay, so it would be charged twice.
    func nextEditableDue(for bill: Bill) -> Date {
        if isOpenAndUpcoming(bill) { return bill.dueDate }
        let series = bills.filter { $0.recurringID == bill.recurringID }
        if let next = series.filter(isOpenAndUpcoming).map(\.dueDate).min() { return next }
        var due = series.map(\.dueDate).max() ?? bill.dueDate
        repeat {
            let next = nextDueDate(after: due, repeats: bill.repeats)
            guard next > due else { return startOfToday }
            due = next
        } while due < startOfToday
        return due
    }

    /// Schedule changes take effect prospectively, never editing historical debt.
    /// Bills due before the one edited keep what they were.
    func replaceBillSeries(_ old: Bill, with replacement: Bill) -> Bool {
        guard !isWriteBlocked, replacement.amount.minorUnits > 0,
              let value = toPlanCurrency(replacement.amount),
              replacement.dueDate >= startOfToday,
              bills.contains(where: { $0.recurringID == old.recurringID && $0.seriesClosed != true }) else { return false }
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
        replacement.systemImage = old.systemImage
        // Same schedule: keep its anchor, so rent on the 31st edited in February
        // doesn't become rent on the 28th.
        if let edited, edited.repeats == replacement.repeats,
           calendar.isDate(edited.dueDate, inSameDayAs: replacement.dueDate) {
            replacement.scheduleAnchor = edited.scheduleAnchor
            replacement.occurrenceIndex = edited.occurrenceIndex
        }
        bills.append(replacement)
        // A later bill already paid early must not be asked for again.
        bills = CycleRoller.materialize(bills, before: plan.end, calendar: calendar)
        let paidDays = Set(bills.filter { $0.recurringID == series && $0.isPaid }.map { calendar.startOfDay(for: $0.dueDate) })
        bills.removeAll { $0.recurringID == replacement.recurringID && $0.dueDate < plan.end && paidDays.contains(calendar.startOfDay(for: $0.dueDate)) }
        persist()
        return true
    }

    // MARK: Check list

    func confirm(_ item: CheckItem) {
        guard checkItems.contains(where: { $0.id == item.id }) else { return }
        if !payments.contains(where: { $0.id == item.id }), !save(item.asPayment) { return }
        checkItems.removeAll { $0.id == item.id }
        persist()
    }

    func reject(_ item: CheckItem) {
        checkItems.removeAll { $0.id == item.id }
        persist()
    }

    func confirmAll() {
        let items = checkItems
        var confirmed = Set<UUID>()
        for item in items {
            guard let payment = validatedPayment(item.asPayment) else { continue }
            if !payments.contains(where: { $0.id == payment.id }) {
                payments.append(withPlanAmount(payment))
            }
            confirmed.insert(item.id)
        }
        checkItems.removeAll { confirmed.contains($0.id) }
        if !confirmed.isEmpty { persist() }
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
        if let rate = payment.planRate ?? rates?.rate(from: payment.amount.currencyCode, to: currencyCode),
           !rate.isNaN, rate > 0,
           let converted = Money.checked(major: payment.amount.decimalValue * rate, currencyCode: currencyCode) {
            payment.planRate = rate
            payment.planAmount = converted
        } else {
            payment.planRate = nil
            payment.planAmount = .zero(currencyCode)
        }
        return payment
    }

    /// Rates matter only when some money isn't in the plan's currency.
    var needsRates: Bool {
        pendingConversionCount > 0 || cards.contains { $0.currencyCode != currencyCode } || bills.contains { !$0.isPaid && $0.amount.currencyCode != currencyCode }
    }

    /// Unpaid bills this cycle that can't be counted until rates arrive.
    var pendingBillCount: Int {
        bills.count { !$0.isPaid && $0.dueDate < plan.end && $0.isValuationPending(planCurrency: currencyCode) }
    }

    /// Values bills saved before valuations existed, with the rates already here.
    @discardableResult
    private func valueBills() -> Bool {
        var changed = false
        for index in bills.indices where bills[index].isValuationPending(planCurrency: currencyCode) {
            guard let value = toPlanCurrency(bills[index].amount) else { continue }
            bills[index].planValuation = value
            changed = true
        }
        return changed
    }

    var pendingConversionCount: Int {
        payments.count { $0.isConversionPending(planCurrency: currencyCode) }
    }

    /// Gets fresh rates (at most every 12 hours) and converts any payments that were waiting.
    /// False when a fetch was needed and failed.
    @discardableResult
    func refreshRates(force: Bool = false) async -> Bool {
        if valueBills() { persist() }
        if !force, let rates, now.timeIntervalSince(rates.updatedAt) < RateTable.maxAge { return true }
        guard let fresh = try? await ExchangeRateService.fetch() else { return false }
        rates = fresh
        let repairedBills = valueBills()
        if pendingConversionCount > 0 {
            payments = payments.map { $0.isConversionPending(planCurrency: currencyCode) ? withPlanAmount($0) : $0 }
            persist()
        } else if repairedBills { persist() }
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
            guard cards[index].currencyCode == card.currencyCode || !payments.contains(where: { $0.touchesCard(card.id) }) else { post(.paymentNeedsMatchingCard); return }
            cards[index] = card
        } else {
            cards.append(card)
        }
        refreshOpeningCash()
        persist()
    }

    /// Deletes a card and its payments. The last card can't be deleted.
    func deleteCard(id: Card.ID) {
        guard !isWriteBlocked, cards.count > 1, cards.contains(where: { $0.id == id }) else { return }
        if lastChange?.payment.touchesCard(id) == true {
            undoTask?.cancel()
            lastChange = nil
        }
        cards.removeAll { $0.id == id }
        // Not `delete`: that reopens the bill a payment settled. The bills were
        // paid, whatever happens to the card they were paid from.
        payments.removeAll { $0.touchesCard(id) }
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
        guard !isWriteBlocked, let code = card(id: cardID)?.currencyCode else { post(.paymentNeedsMatchingCard); return 0 }
        var added = 0
        // A file that names its own currency is read in that currency, so a row
        // in another one can't go on this card without mixing two currencies
        // into one balance. `importable(_:onto:)` is what the sheet counts.
        for row in rows where importable(row, onto: code) && !isLikelyCopy(row, currencyCode: code, cardID: cardID) {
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

    /// `cardID` narrows the match: the same amount and note on a different card
    /// is a second real payment, not a re-import of the first.
    func isLikelyCopy(_ row: ImportedRow, currencyCode code: String? = nil, cardID: Card.ID? = nil) -> Bool {
        let code = code ?? currencyCode
        return payments.contains { payment in
            calendar.isDate(payment.date, inSameDayAs: row.date)
                && (cardID == nil || payment.cardID == cardID)
                && payment.kind == (row.isMoneyIn ? .moneyIn : .moneyOut)
                && payment.amount.currencyCode == code
                && payment.amount.minorUnits == row.minorUnits
                && payment.note.localizedCaseInsensitiveCompare(row.note) == .orderedSame
        }
    }

    // MARK: Setup

    /// Replaces everything with the plan built in onboarding.
    func start(with plan: SpendingPlan, bills: [Bill], card: Card) {
        undoTask?.cancel()
        lastChange = nil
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
        self.bills = CycleRoller.materialize(bills, before: plan.end, calendar: calendar)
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
    ///
    /// `leavingShare` is for a file that can't be opened: Settings is out of reach
    /// then, so this phone also forgets the shared plan, once the files are gone.
    func deleteAll(leavingShare: Bool = false) throws {
        guard leavingShare || !sharing.isActive else { throw SharedPlanService.SharingError.leaveBeforeDeleting }
        pendingWrite?.cancel()
        writeSequence += 1
        try writer?.delete(sequence: writeSequence)
        if leavingShare { sharing.forget() }
        apply(.empty(currencyCode: currencyCode, now: now, calendar: calendar))
        loadFailure = nil
        isWriteBlocked = false
        if writer != nil {
            UserDefaults.standard.set(false, forKey: "hasFinishedOnboarding")
            publishWidgetSnapshot()
            Task { await Reminders.reschedule(for: self) }
        }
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
        guard !isWriteBlocked else { return }
        let expanded = CycleRoller.materialize(bills, before: plan.end, calendar: calendar)
        if expanded != bills { bills = expanded }
        syncDerivedLimit()
        guard !isWriteBlocked, writer != nil else { return }
        enqueueWrite()
    }

    private func didPersist(scheduleSharing: Bool = true) {
        if scheduleSharing { hasUnsyncedWrite = false }
        publishWidgetSnapshot()
        if self === MoneyStore.shared {
            // A paid bill or a new payment changes tomorrow's reminders.
            Task { await Reminders.reschedule(for: self) }
        }
        if scheduleSharing, sharing.isActive {
            Task { await syncSharedPlan() }
        }
    }

    /// Hands the file to `SnapshotWriter` and lets the main actor carry on.
    private func enqueueWrite() {
        guard let writer else { return }
        hasUnsyncedWrite = true
        writeSequence += 1
        let sequence = writeSequence
        pendingWrite?.cancel()
        let value = snapshot
        pendingWrite = Task { @MainActor [weak self] in
            guard let self, !Task.isCancelled, sequence == self.writeSequence else { return }
            let result = await Task.detached(priority: .utility) {
                Result { try writer.write(value, sequence: sequence) }
            }.value
            guard sequence == self.writeSequence else { return }
            switch result {
            case .success:
                self.saveError = nil
                self.didPersist()
            case .failure(let error): self.saveError = error.localizedDescription
            }
        }
    }

    private func flush() {
        guard !isWriteBlocked, writer != nil else { return }
        do { try commitDurably() } catch { saveError = error.localizedDescription }
    }

    /// A sync checkpoint must not advance until the applied records are durable.
    /// Waits for the write, but encodes and writes away from the main actor.
    func commitInBackground() async throws {
        guard !isWriteBlocked, let writer else { throw CocoaError(.fileWriteUnknown) }
        let expanded = CycleRoller.materialize(bills, before: plan.end, calendar: calendar)
        if expanded != bills { bills = expanded }
        syncDerivedLimit()
        writeSequence += 1
        let sequence = writeSequence
        pendingWrite?.cancel()
        let value = snapshot
        let result = await Task.detached(priority: .utility) {
            Result { try writer.write(value, sequence: sequence) }
        }.value
        // A newer change landed meanwhile; its own write reports for itself.
        let isNewest = sequence == writeSequence
        switch result {
        case .success:
            guard isNewest else { return }
            saveError = nil
            didPersist(scheduleSharing: false)
        case .failure(let error):
            if isNewest { saveError = error.localizedDescription }
            throw error
        }
    }

    private func commitDurably() throws {
        guard !isWriteBlocked, let writer else { throw CocoaError(.fileWriteUnknown) }
        let expanded = CycleRoller.materialize(bills, before: plan.end, calendar: calendar)
        if expanded != bills { bills = expanded }
        syncDerivedLimit()
        writeSequence += 1
        let sequence = writeSequence
        pendingWrite?.cancel()
        do {
            try writer.write(snapshot, sequence: sequence)
            saveError = nil
            didPersist()
        } catch {
            saveError = error.localizedDescription
            throw error
        }
    }

    private func apply(_ snapshot: MoneySnapshot) {
        undoTask?.cancel()
        lastChange = nil
        cards = snapshot.cards
        payments = snapshot.payments
        bills = CycleRoller.materialize(snapshot.bills, before: snapshot.plan.end, calendar: calendar)
        plan = snapshot.plan
        checkItems = snapshot.checkItems
        debts = snapshot.debts
        things = snapshot.things
        archivedCycles = snapshot.archivedCycles
        unseenCycleSummary = snapshot.unseenCycleSummary
        defaultCardID = snapshot.defaultCardID
        valueBills()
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
