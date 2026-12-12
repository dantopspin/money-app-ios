import Foundation
import Testing
import UserNotifications
@testable import MoneyApp

@MainActor
struct AddPaymentModelTests {
    let now = Date(timeIntervalSince1970: 1_800_000_000)
    let calendar = Calendar(identifier: .gregorian)

    func makeStore(currency: String = "GBP", cards: [Card] = [], payments: [Payment] = [], limit: Int = 30_000) -> MoneyStore {
        let start = calendar.startOfDay(for: now)
        let end = calendar.date(byAdding: .day, value: 30, to: start) ?? start
        let plan = SpendingPlan(limit: Money(minorUnits: limit, currencyCode: currency), start: start, end: end)
        let store = MoneyStore(snapshot: MoneySnapshot(cards: cards, payments: payments, bills: [], plan: plan, checkItems: []), now: now, calendar: calendar)
        store.rates = RateTable(base: "GBP", rates: ["GBP": 1, "JPY": 200], updatedAt: now)
        return store
    }

    func card(_ currency: String = "GBP", opening: Int = 100_000) -> Card {
        Card(name: "Everyday", currencyCode: currency, tint: .violet, openingBalance: opening)
    }

    func type(_ digits: [Int], into model: AddPaymentModel) {
        for digit in digits { model.press(.digit(digit)) }
    }

    // MARK: On appear

    @Test("With no card yet, the decimals are the plan's", arguments: [("JPY", 0), ("KWD", 3), ("GBP", 2)])
    func decimalsWithoutACard(currency: String, digits: Int) {
        let model = AddPaymentModel(editing: nil, currencyCode: "GBP")
        model.start(in: makeStore(currency: currency))
        #expect(model.cardID == nil)
        #expect(model.input.fractionDigits == digits)
    }

    @Test("A new payment takes the default card, its decimals and the store's clock")
    func startsFromTheStore() {
        let yen = card("JPY")
        let model = AddPaymentModel(editing: nil, currencyCode: "GBP")
        model.start(in: makeStore(cards: [yen]))
        #expect(model.cardID == yen.id)
        #expect(model.input.fractionDigits == 0)
        #expect(model.date == now)
    }

    @Test("Appearing again doesn't undo a picked day or a typed amount")
    func startsOnce() {
        let store = makeStore(cards: [card()])
        let model = AddPaymentModel(editing: nil, currencyCode: "GBP")
        model.start(in: store)
        let picked = now.addingTimeInterval(-86_400 * 3)
        model.date = picked
        type([1, 2], into: model)
        model.start(in: store)
        #expect(model.date == picked)
        #expect(model.input.minorUnits == 1_200)
    }

    @Test("A payment being edited keeps its date and amount, whatever its card's decimals")
    func editingKeepsItsOwn() {
        let yen = card("JPY")
        let old = Payment(amount: Money(minorUnits: 1_250, currencyCode: "GBP"), category: .groceries, cardID: yen.id, date: now.addingTimeInterval(-999))
        let model = AddPaymentModel(editing: old, currencyCode: "GBP")
        model.start(in: makeStore(cards: [yen]))
        #expect(model.date == old.date)
        #expect(model.input.minorUnits == 1_250)
    }

    // MARK: Suggestions

    @Test("A suggestion comes from the same kind, and follows a change of kind")
    func suggestsByKind() {
        let id = UUID()
        let amount = Money(minorUnits: 100, currencyCode: "GBP")
        let past = [
            Payment(amount: amount, category: .shopping, cardID: id, note: "Market", date: now),
            Payment(kind: .moneyIn, amount: amount, category: .income, cardID: id, note: "Market", date: now),
            Payment(kind: .move, amount: amount, category: .transport, cardID: id, note: "Market", date: now),
        ]
        let model = AddPaymentModel(editing: nil, currencyCode: "GBP")
        model.note = "Market"
        model.suggestCategory(from: past)
        #expect(model.suggestedCategory == .shopping)
        model.kind = .moneyIn
        model.suggestCategory(from: past)
        #expect(model.suggestedCategory == .income)
        model.kind = .move
        model.suggestCategory(from: past)
        #expect(model.suggestedCategory == nil)
        #expect(model.category == .shopping, "A move changed what an expense was for")
    }

    @Test("Emptying the note or matching nothing clears the suggestion", arguments: ["", "   ", "Nothing like it"])
    func clearsSuggestion(note: String) {
        let past = [Payment(amount: Money(minorUnits: 100, currencyCode: "GBP"), category: .shopping, cardID: UUID(), note: "Market", date: now)]
        let model = AddPaymentModel(editing: nil, currencyCode: "GBP")
        model.note = "Market"
        model.suggestCategory(from: past)
        #expect(model.suggestedCategory == .shopping)
        model.note = note
        model.suggestCategory(from: past)
        #expect(model.suggestedCategory == nil)
    }

    // MARK: Balance before

    @Test("The edited payment is taken back out of its card", arguments: [Payment.Kind.moneyOut, .moneyIn])
    func balanceWithoutTheEdited(kind: Payment.Kind) {
        let everyday = card()
        let old = Payment(kind: kind, amount: Money(minorUnits: 2_500, currencyCode: "GBP"), category: .groceries, cardID: everyday.id, date: now)
        let store = makeStore(cards: [everyday], payments: [old])
        #expect(store.balance(of: everyday).minorUnits != 100_000)
        #expect(AddPaymentModel(editing: old, currencyCode: "GBP").balanceBefore(everyday, in: store).minorUnits == 100_000)
        #expect(AddPaymentModel(editing: nil, currencyCode: "GBP").balanceBefore(everyday, in: store) == store.balance(of: everyday))
    }

    @Test("Both sides of an edited move are taken back out")
    func balanceWithoutTheMove() {
        let from = card(), to = card("JPY")
        let move = Payment(kind: .move, amount: Money(minorUnits: 1_000, currencyCode: "GBP"), category: .other, cardID: from.id, date: now, destinationCardID: to.id, destinationAmount: Money(minorUnits: 2_000, currencyCode: "JPY"))
        let store = makeStore(cards: [from, to], payments: [move])
        let model = AddPaymentModel(editing: move, currencyCode: "GBP")
        #expect(model.balanceBefore(from, in: store).minorUnits == 100_000)
        #expect(model.balanceBefore(to, in: store).minorUnits == 100_000)
    }

    @Test("A move whose amount isn't in its card's currency doesn't stop the app")
    func mismatchedMove() {
        let from = card(), to = card("JPY")
        let move = Payment(kind: .move, amount: Money(minorUnits: 1_000, currencyCode: "GBP"), category: .other, cardID: from.id, date: now, destinationCardID: to.id, destinationAmount: Money(minorUnits: 1_000, currencyCode: "GBP"))
        let store = makeStore(cards: [from, to], payments: [move])
        #expect(AddPaymentModel(editing: move, currencyCode: "GBP").balanceBefore(to, in: store) == store.balance(of: to))
    }

    @Test("A balance at the end of Int doesn't overflow")
    func balanceSaturates() {
        let rich = card(opening: .max)
        // Not in the store, so nothing has been taken off yet.
        let old = Payment(amount: Money(minorUnits: 500, currencyCode: "GBP"), category: .groceries, cardID: rich.id, date: now)
        #expect(AddPaymentModel(editing: old, currencyCode: "GBP").balanceBefore(rich, in: makeStore(cards: [rich])).minorUnits == .max)
    }

    // MARK: Meter

    func started(_ store: MoneyStore) -> AddPaymentModel {
        let model = AddPaymentModel(editing: nil, currencyCode: "GBP")
        model.start(in: store)
        return model
    }

    @Test("The meter counts the typed amount off today's number")
    func meterCounts() {
        let model = started(makeStore(cards: [card()]))
        let store = makeStore(cards: [card()])
        #expect(model.meter(in: store) == .left(1_000))
        type([4], into: model)
        #expect(model.meter(in: store) == .leftAfter(600, converted: nil))
        type([0], into: model)
        #expect(model.meter(in: store) == .overAfter(3_000, converted: nil))
        model.date = now.addingTimeInterval(-86_400)
        #expect(model.meter(in: store) == .countsOn(model.date))
    }

    @Test("Another currency is shown in the plan's, and hidden without a rate")
    func meterConverts() {
        let store = makeStore(cards: [card("JPY")])
        let model = started(store)
        type([8, 0, 0], into: model)
        #expect(model.meter(in: store) == .leftAfter(600, converted: Money(minorUnits: 400, currencyCode: "GBP")))
        store.rates = nil
        #expect(model.meter(in: store) == nil)
    }

    @Test("Income names the card; moves, edits and bills have no meter")
    func meterByKind() {
        let everyday = card()
        let store = makeStore(cards: [everyday])
        let model = started(store)
        model.kind = .moneyIn
        #expect(model.meter(in: store) == .moneyIn)
        type([5], into: model)
        #expect(model.meter(in: store) == .goesTo(cardName: "Everyday"))
        model.kind = .move
        #expect(model.meter(in: store) == nil)
        let old = Payment(amount: Money(minorUnits: 100, currencyCode: "GBP"), category: .bills, cardID: everyday.id, date: now)
        #expect(AddPaymentModel(editing: old, currencyCode: "GBP").meter(in: store) == nil)
    }

    @Test("A number at the end of Int doesn't overflow")
    func meterSaturates() {
        let everyday = card()
        let huge = Payment(amount: Money(minorUnits: .max, currencyCode: "GBP"), category: .groceries, cardID: everyday.id, date: now)
        let store = makeStore(cards: [everyday], payments: [huge, huge], limit: 0)
        store.bills = [Bill(name: "Huge", amount: Money(minorUnits: .max, currencyCode: "GBP"), dueDate: now)]
        let model = started(store)
        #expect(store.allowance.remainingToday == .min)
        #expect(model.meter(in: store) == .over(.max))
        type([9], into: model)
        #expect(model.meter(in: store) == .overAfter(.max, converted: nil))
    }
}

@MainActor
struct LatestOnlyTests {
    /// Holds work open until the test lets it go.
    @MainActor
    final class Gate {
        private var waiting: CheckedContinuation<Void, Never>?
        private var isOpen = false
        func wait() async { if !isOpen { await withCheckedContinuation { waiting = $0 } } }
        func open() { isOpen = true; waiting?.resume(); waiting = nil }
    }

    @Test("Calls while one runs become a single run of the newest, never overlapping")
    func coalesces() async {
        let queue = LatestOnly()
        let gate = Gate()
        var ran: [Int] = []
        var active = 0
        var sawStale = false
        let first = Task {
            await queue.run { isCurrent in
                active += 1
                await gate.wait()
                sawStale = !isCurrent()
                ran.append(0)
                active -= 1
            }
        }
        while active == 0 { await Task.yield() }
        for number in 1...5 {
            await queue.run { isCurrent in
                #expect(active == 0, "Two rebuilds at once")
                #expect(isCurrent())
                ran.append(number)
            }
        }
        #expect(ran.isEmpty)
        gate.open()
        await first.value
        #expect(ran == [0, 5])
        #expect(sawStale)
    }

    @Test("It runs again after finishing")
    func runsAgain() async {
        let queue = LatestOnly()
        var runs = 0
        for _ in 0..<3 { await queue.run { _ in runs += 1 } }
        #expect(runs == 3)
    }
}

@MainActor
struct ReminderRequestTests {
    let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/London") ?? .gmt
        return calendar
    }()

    func date(_ month: Int, _ day: Int, _ hour: Int) -> Date {
        calendar.date(from: DateComponents(year: 2027, month: month, day: day, hour: hour)) ?? .distantPast
    }

    func makeStore(now: Date, bills: [Bill]) -> MoneyStore {
        let start = calendar.startOfDay(for: now)
        let plan = SpendingPlan(limit: Money(minorUnits: 100_000, currencyCode: "GBP"), start: start, end: calendar.date(byAdding: .day, value: 20, to: start) ?? start)
        let store = MoneyStore(snapshot: MoneySnapshot(cards: [], payments: [], bills: [], plan: plan, checkItems: []), now: now, calendar: calendar)
        store.bills = bills
        return store
    }

    func components(_ request: UNNotificationRequest?) -> DateComponents? {
        (request?.trigger as? UNCalendarNotificationTrigger)?.dateComponents
    }

    @Test("Unpaid bills are reminded at six the evening before, paid and past ones aren't")
    func billReminders() throws {
        func bill(_ name: String, _ day: Int) -> Bill {
            Bill(name: name, amount: Money(minorUnits: 5_000, currencyCode: "GBP"), dueDate: date(5, day, 9))
        }
        var paid = bill("Paid", 9)
        paid.paidOn = date(5, 1, 9)
        // Today's and tomorrow's evenings-before have passed by seven.
        let requests = Reminders.billRequests(for: makeStore(now: date(5, 5, 19), bills: [bill("Later", 12), paid, bill("Tomorrow", 6), bill("Today", 5), bill("Past", 4), bill("Soon", 8)]))
        #expect(requests.map(\.content.title) == ["Soon is due tomorrow", "Later is due tomorrow"])
        let first = try #require(components(requests.first))
        #expect(first.day == 7 && first.hour == 18)
    }

    @Test func shortfallHintRespectsNotificationPrivacy() throws {
        let bill = Bill(name: "Private rent", amount: Money(minorUnits: 150_000, currencyCode: "GBP"), dueDate: date(5, 8, 9))
        let store = makeStore(now: date(5, 5, 9), bills: [bill])
        let visible = try #require(Reminders.billRequests(for: store, redacted: false).first)
        let hidden = try #require(Reminders.billRequests(for: store, redacted: true).first)
        let locale = AppLanguage.activeEffectiveLocale()
        let amount = bill.amount.formatted(locale: locale)
        let warning = AppLanguage.localized("\(amount) is due tomorrow. Review your plan for a shortfall.", locale: locale)
        #expect(visible.content.body == warning)
        #expect(!hidden.content.title.contains(bill.name))
        #expect(hidden.content.body == AppLanguage.localized("Open Koppi to review your upcoming bill.", locale: locale))
    }

    @Test("At most 20 bills, so the rest of the app's reminders fit")
    func billCap() {
        let bills = (0..<30).map { Bill(name: "B\($0)", amount: Money(minorUnits: 100, currencyCode: "GBP"), dueDate: date(5, 8, 9)) }
        #expect(Reminders.billRequests(for: makeStore(now: date(5, 5, 9), bills: bills)).count == 20)
    }

    @Test func missedSlotsDoNotStarveFutureRenewals() {
        let missed = (0..<30).map { Bill(name: "Missed \($0)", amount: Money(minorUnits: 100, currencyCode: "GBP"), dueDate: date(5, 6, 9), isSubscription: true) }
        let future = (0..<25).map { Bill(name: "Future \($0)", amount: Money(minorUnits: 100, currencyCode: "GBP"), dueDate: date(5, 8, 9), isSubscription: true) }
        let requests = Reminders.billRequests(for: makeStore(now: date(5, 5, 19), bills: missed + future))
        #expect(requests.count == 20)
        #expect(requests.allSatisfy { $0.content.title.hasPrefix("Future") })
    }

    @Test("The morning number is today's before eight, tomorrow's after")
    func morning() {
        let early = Reminders.morningRequest(for: makeStore(now: date(5, 5, 7), bills: []))
        #expect(components(early)?.day == 5)
        #expect(components(early)?.hour == 8)
        #expect(components(Reminders.morningRequest(for: makeStore(now: date(5, 5, 9), bills: [])))?.day == 6)
    }

    @Test("Each Settings switch drops only its own reminders", arguments: [(true, true), (true, false), (false, true), (false, false)])
    func switches(bills: Bool, morning: Bool) throws {
        let name = "reminders.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        defaults.set(bills, forKey: Reminders.billsKey)
        defaults.set(morning, forKey: Reminders.morningKey)
        let store = makeStore(now: date(5, 5, 9), bills: [Bill(name: "Rent", amount: Money(minorUnits: 100, currencyCode: "GBP"), dueDate: date(5, 8, 9))])
        let ids = Reminders.buildRequests(for: store, defaults: defaults).map(\.identifier)
        #expect(ids.contains { $0.hasPrefix("bill.") } == bills)
        #expect(ids.contains("morning") == morning)
    }
}

@MainActor
struct ApplePayCaptureDedupTests {
    @Test("Immediate repeated Apple Pay capture is idempotent")
    func repeatCapture() throws {
        let store = MoneyStore.sample()
        let card = try #require(store.defaultCard)
        store.checkItems = []
        let amount = Money(minorUnits: 450, currencyCode: card.currencyCode)
        #expect(store.catchPayment(amount: amount, merchant: "Coffee"))
        #expect(store.catchPayment(amount: amount, merchant: " coffee "))
        #expect(store.checkItems.count == 1)
        store.now = store.now.addingTimeInterval(6)
        #expect(store.catchPayment(amount: amount, merchant: "Coffee"))
        #expect(store.checkItems.count == 2)
    }
}
