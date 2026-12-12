import Foundation
import Testing
@testable import MoneyApp

@MainActor
struct DailyFlowTests {
    private var calendar: Calendar {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = .gmt
        return cal
    }

    private let start = Date(timeIntervalSince1970: 1_735_689_600)
    private let bank = Card(name: "Bank", currencyCode: "USD", tint: .mint, openingBalance: 100000)
    private func usd(_ amount: Int) -> Money { Money(minorUnits: amount, currencyCode: "USD") }
    private var end: Date { start.addingTimeInterval(7 * 86400) }
    private func store(_ payments: [Payment], cards: [Card]? = nil) -> MoneyStore {
        let plan = SpendingPlan(limit: usd(100000), start: start, end: end, rhythm: .weekly, cycleOpeningCash: 100000)
        let snapshot = MoneySnapshot(cards: cards ?? [bank], payments: payments, bills: [], plan: plan, checkItems: [])
        return MoneyStore(snapshot: snapshot, now: start, calendar: calendar)
    }

    @Test func quickLogMatchesFullRanking() {
        var payments: [Payment] = []
        for index in 0..<2000 {
            let item = Payment(amount: usd(100 + index % 300), category: .other, cardID: bank.id,
                               date: start.addingTimeInterval(-Double(index % 30)))
            payments.append(item)
        }
        func ranked(_ limit: Int) -> [QuickLogItem] {
            QuickLogRanking.items(from: payments, currencyCode: "USD", now: start, calendar: calendar, limit: limit)
        }
        let all = ranked(300)
        #expect(all.count == 300)
        for limit in 0...9 { #expect(ranked(limit) == Array(all.prefix(limit))) }
    }

    @Test func activityRespectsClockAndEdits() {
        let item = Payment(amount: usd(1), category: .other, cardID: bank.id, date: end)
        let value = store([item])
        #expect(value.checkActivity().isEmpty)
        value.now = end.addingTimeInterval(-1)
        #expect(value.checkActivity().isEmpty)
        value.now = end
        #expect(value.checkActivity()[bank.id] == end)
        value.now = start
        #expect(value.checkActivity().isEmpty)
        value.payments[0].date = start
        #expect(value.checkActivity()[bank.id] == start)
    }
    @Test func payExcludesGiftsRefundsAndTrackedDeposits() throws {
        let tracked = Card(name: "Business", currencyCode: "USD", tint: .mint, openingBalance: 0, isSpendable: false)
        func deposit(_ amount: Int, _ category: SpendCategory, _ card: Card) -> Payment {
            Payment(kind: .moneyIn, amount: usd(amount), category: category, cardID: card.id, date: start)
        }
        let other = [deposit(500, .refund, bank), deposit(2000, .gift, bank), deposit(9000, .income, tracked)]
        let none = store(other, cards: [bank, tracked])
        none.now = end
        try #require(none.rollCyclesIfNeeded())
        #expect(none.paydayIncomeSuggestion == nil)
        let value = store(other + [deposit(30000, .income, bank)], cards: [bank, tracked])
        value.now = end
        try #require(value.rollCyclesIfNeeded())
        #expect(value.paydayIncomeSuggestion == usd(30000))
        #expect(!value.logPaydayIncome(cardID: bank.id, amount: usd(30001)))
        var refund = deposit(200, .refund, bank)
        refund.date = end
        try #require(value.save(refund))
        #expect(value.paydayIncomeSuggestion == usd(30000))
        try #require(value.logPaydayIncome(cardID: bank.id, amount: usd(30000)))
        #expect(value.paydayIncomeSuggestion == nil)
    }
    @Test func paydayUsesPriorAccountAndRechecksScheduledIncome() throws {
        let other = Card(name: "Salary", currencyCode: "USD", tint: .mint, openingBalance: 0)
        let pay = Payment(kind: .moneyIn, amount: usd(1000), category: .income, cardID: other.id, date: start)
        let second = Payment(kind: .moneyIn, amount: usd(2000), category: .income, cardID: bank.id, date: start)
        let multiple = store([pay, second], cards: [bank, other])
        multiple.now = end
        try #require(multiple.rollCyclesIfNeeded())
        #expect(multiple.paydayIncomeSuggestion == nil)
        let value = store([pay], cards: [bank, other])
        value.now = end
        try #require(value.rollCyclesIfNeeded())
        #expect(value.paydayIncomeCard?.id == other.id)
        #expect(!value.logPaydayIncome(cardID: bank.id, amount: usd(1000)))
        var upcoming = second
        upcoming.date = end.addingTimeInterval(3600)
        value.payments.append(upcoming)
        #expect(value.paydayIncomeSuggestion == nil)
        value.payments.removeLast()
        #expect(value.paydayIncomeCard?.id == other.id)
        value.payments[0].category = .refund
        #expect(value.paydayIncomeSuggestion == nil)
    }
    @Test func merchantCompletionIsExplicitAndCurrencySafe() throws {
        let other = Card(name: "Daily", currencyCode: "USD", tint: .mint, openingBalance: 0)
        let euro = Card(name: "Euro", currencyCode: "EUR", tint: .mint, openingBalance: 0)
        let exact = Payment(amount: usd(550), category: .eatingOut, cardID: other.id, note: "Café Moon", date: start)
        let newer = Payment(amount: usd(1000), category: .shopping, cardID: bank.id, note: "Café Moon Gifts", date: end)
        let value = store([exact, newer], cards: [bank, other, euro])
        let model = AddPaymentModel(editing: nil, currencyCode: "USD")
        model.cardID = bank.id
        model.note = "cafe moon"
        model.suggestCategory(from: value.payments, revision: value.paymentsRevision)
        #expect(model.category == .eatingOut)
        #expect(model.merchantChoice(in: value)?.account?.id == other.id)
        #expect(model.cardID == bank.id)
        #expect(model.input.isEmpty)
        model.selectCategory(.health)
        model.note = "Cafe Mion"
        model.suggestCategory(from: value.payments, revision: value.paymentsRevision)
        #expect(model.merchantChoice(in: value)?.name == "Café Moon")
        #expect(model.category == .health)
        model.cardID = euro.id
        #expect(model.merchantChoice(in: value)?.account == nil)
        value.payments.removeAll()
        #expect(model.merchantChoice(in: value) == nil)
        model.kind = .move
        #expect(model.merchantSuggestion == nil)
    }
    @Test func spellingIsOptInAndSupportsCyrillic() {
        #expect(MerchantRule.closeSpelling("кофйеня", "кофейня"))
        #expect(MerchantRule.closeSpelling("кофеня", "кофейня"))
        #expect(MerchantRule.closeSpelling("coffeee", "coffee"))
        #expect(!MerchantRule.closeSpelling("12345", "12346"))
        #expect(!MerchantRule.closeSpelling("salt", "sale"))
        #expect(!MerchantRule.closeSpelling("coffee", "toffeee"))
        let item = Payment(amount: usd(123), category: .other, cardID: bank.id, note: "Кофейня", date: start)
        #expect(store([item]).suggestedSpelling(for: "Кофйеня") == "Кофейня")
    }
    @Test func compareOnlyAdjacentValuedPeriods() throws {
        let plan = store([]).plan
        let expense = Payment(amount: usd(600), category: .other, cardID: bank.id, date: start)
        let summary = CycleRoller.summary(of: plan, payments: [expense], bills: [])
        var prior = summary
        prior.start = start.addingTimeInterval(-7 * 86400)
        prior.end = start
        prior.spent = usd(800)
        #expect(summary.spendingChange(from: prior, calendar: calendar) == usd(-200))
        prior.start = prior.start.addingTimeInterval(86400)
        #expect(summary.spendingChange(from: prior, calendar: calendar) == nil)
        prior.start = prior.start.addingTimeInterval(-86400)
        prior.hasUnpricedPayments = nil
        #expect(summary.spendingChange(from: prior, calendar: calendar) == nil)
        prior.hasUnpricedPayments = false
        let euro = Payment(amount: Money(minorUnits: 2000, currencyCode: "EUR"), category: .other, cardID: bank.id, date: start)
        let partial = CycleRoller.summary(of: plan, payments: [expense, euro], bills: [])
        #expect(partial.spent == usd(600))
        #expect(partial.hasUnpricedPayments == true)
        #expect(partial.spendingChange(from: prior, calendar: calendar) == nil)
        let data = try JSONEncoder().encode(partial)
        #expect(try JSONDecoder().decode(CycleSummary.self, from: data) == partial)
    }
}
