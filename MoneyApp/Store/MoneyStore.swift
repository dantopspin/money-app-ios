import Foundation
import Observation

/// The single source of truth for money data. Views read it from the environment.
@MainActor
@Observable
final class MoneyStore {
    var cards: [Card]
    var payments: [Payment]
    var bills: [Bill]
    var plan: SpendingPlan
    var checkItems: [CheckItem]
    var debts: [Debt]
    var things: [OwnedThing]

    /// The last saved payment, while its Undo is still offered.
    private(set) var undoablePayment: Payment?
    /// Set when saving to disk fails, so the UI can say so.
    var saveError: String?

    /// Injected so previews and tests can pin "today".
    var now: Date
    var calendar: Calendar

    @ObservationIgnored private var undoTask: Task<Void, Never>?

    init(snapshot: MoneySnapshot, now: Date = .now, calendar: Calendar = .current) {
        cards = snapshot.cards
        payments = snapshot.payments
        bills = snapshot.bills
        plan = snapshot.plan
        checkItems = snapshot.checkItems
        debts = snapshot.debts
        things = snapshot.things
        self.now = now
        self.calendar = calendar
    }

    /// The app's one store. Siri and Shortcuts intents run in the app process
    /// and use the same instance, so the screen updates as they save.
    static let shared = MoneyStore.launch()

    /// Saved data if there is any, otherwise the sample month.
    static func launch() -> MoneyStore {
        if let saved = MoneySnapshot.load() {
            MoneyStore(snapshot: saved)
        } else {
            sample()
        }
    }

    // MARK: Derived numbers

    var currencyCode: String { plan.currencyCode }

    var allowance: DailyAllowance {
        AllowanceCalculator.compute(plan: plan, payments: payments, bills: bills, now: now, calendar: calendar)
    }

    var forecast: PaydayForecast {
        PaydayForecast.compute(plan: plan, payments: payments, bills: bills, now: now, calendar: calendar)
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

    var spentThisPeriod: Int {
        payments.filter { plan.contains($0.date) && $0.isSpending }.sum
    }

    func spent(on category: SpendCategory) -> Int {
        payments.filter { plan.contains($0.date) && $0.isSpending && $0.category == category }.sum
    }

    func balance(of card: Card) -> Money {
        var total = card.openingBalance
        for payment in payments where payment.cardID == card.id {
            switch payment.kind {
            case .moneyIn: total += payment.amount.minorUnits
            case .moneyOut: total -= payment.amount.minorUnits
            case .move: total -= payment.amount.minorUnits
            }
        }
        return Money(minorUnits: total, currencyCode: card.currencyCode)
    }

    /// The stack's tiles: "All cards" first, then each card.
    /// The prototype adds only cards in the plan currency to "All cards";
    /// combined totals at today's rate need an exchange-rate service.
    var cardSummaries: [CardSummary] {
        let sameCurrency = cards.filter { $0.currencyCode == currencyCode }
        let total = sameCurrency.reduce(0) { $0 + balance(of: $1).minorUnits }
        let all = CardSummary(id: .all, name: String(localized: "All cards"), balance: Money(minorUnits: total, currencyCode: currencyCode), tint: .ink, lastFour: nil)
        return [all] + cards.map { card in
            CardSummary(id: .card(card.id), name: card.name, balance: balance(of: card), tint: card.tint, lastFour: card.lastFour)
        }
    }

    func card(id: Card.ID) -> Card? {
        cards.first { $0.id == id }
    }

    /// History grouped by day, newest first, filtered by search text and kind.
    func daySections(matching search: String, filter: HistoryFilter) -> [DaySection] {
        let query = search.trimmingCharacters(in: .whitespaces)
        let matching = payments.filter { payment in
            guard filter.includes(payment) else { return false }
            guard !query.isEmpty else { return true }
            return payment.note.localizedStandardContains(query)
                || String(localized: payment.category.title).localizedStandardContains(query)
                || payment.amount.decimalValue.description.localizedStandardContains(query)
        }
        let grouped = Dictionary(grouping: matching) { calendar.startOfDay(for: $0.date) }
        return grouped.keys.sorted(by: >).map { day in
            let items = (grouped[day] ?? []).sorted { $0.date > $1.date }
            let out = items.filter(\.isSpending).sum
            return DaySection(day: day, payments: items, totalOut: Money(minorUnits: out, currencyCode: currencyCode))
        }
    }

    /// Days with at least one payment this period, for chart thresholds.
    var trackedPaymentCount: Int {
        payments.count { plan.contains($0.date) }
    }

    // MARK: Changes

    /// Inserts a new payment or replaces the one with the same id.
    func save(_ payment: Payment) {
        if let index = payments.firstIndex(where: { $0.id == payment.id }) {
            payments[index] = payment
        } else {
            payments.append(payment)
            offerUndo(for: payment)
        }
        persist()
    }

    func delete(_ payment: Payment) {
        payments.removeAll { $0.id == payment.id }
        if let billID = payment.billID, let index = bills.firstIndex(where: { $0.id == billID }) {
            bills[index].paidOn = nil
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

    func undoLastSave() {
        guard let payment = undoablePayment else { return }
        delete(payment)
        undoablePayment = nil
        undoTask?.cancel()
    }

    /// "Mark paid": records the bill's payment and marks it paid today.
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
        payments.append(contentsOf: items.map(\.asPayment))
        persist()
    }

    /// After "Fix it", drop the item if the edited payment was saved.
    func resolveIfSaved(_ item: CheckItem) {
        guard payments.contains(where: { $0.id == item.id }) else { return }
        checkItems.removeAll { $0.id == item.id }
        persist()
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
            .filter { $0.isOpen && $0.direction == direction && $0.amount.currencyCode == currencyCode }
            .reduce(0) { $0 + $1.amount.minorUnits }
        return Money(minorUnits: total, currencyCode: currencyCode)
    }

    var netWorth: NetWorth {
        NetWorth.compute(cardBalances: cards.map(balance(of:)), things: things, debts: debts, currencyCode: currencyCode)
    }

    // MARK: Import

    /// Adds imported payments to a card, skipping ones that look like copies
    /// (same day, amount and note). Returns how many were added.
    @discardableResult
    func importPayments(_ rows: [ImportedRow], into cardID: Card.ID) -> Int {
        var added = 0
        for row in rows where !isLikelyCopy(row) {
            let money = Money(minorUnits: row.minorUnits, currencyCode: currencyCode)
            let kind: Payment.Kind = row.isMoneyIn ? .moneyIn : .moneyOut
            payments.append(Payment(
                kind: kind,
                amount: money,
                category: kind == .moneyIn ? .income : row.category,
                cardID: cardID,
                note: row.note,
                date: row.date
            ))
            added += 1
        }
        persist()
        return added
    }

    func isLikelyCopy(_ row: ImportedRow) -> Bool {
        payments.contains { payment in
            calendar.isDate(payment.date, inSameDayAs: row.date)
                && payment.amount.minorUnits == row.minorUnits
                && payment.note.localizedCaseInsensitiveCompare(row.note) == .orderedSame
        }
    }

    // MARK: Setup

    /// Replaces everything with the plan built in onboarding.
    func start(with plan: SpendingPlan, bills: [Bill], card: Card) {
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

    func deleteAll() {
        MoneySnapshot.deleteSaved()
        apply(MoneyStore.sampleSnapshot(now: now, calendar: calendar))
    }

    // MARK: Persistence

    var snapshot: MoneySnapshot {
        MoneySnapshot(cards: cards, payments: payments, bills: bills, plan: plan, checkItems: checkItems, debts: debts, things: things)
    }

    func save() {
        persist()
    }

    private func persist() {
        do {
            try snapshot.save()
            saveError = nil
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
    }

    private func offerUndo(for payment: Payment) {
        undoablePayment = payment
        undoTask?.cancel()
        undoTask = Task { [weak self] in
            try? await Task.sleep(for: Metrics.undoWindow)
            guard !Task.isCancelled else { return }
            self?.undoablePayment = nil
        }
    }
}
