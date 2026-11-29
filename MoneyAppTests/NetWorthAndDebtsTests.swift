import Foundation
import Testing
@testable import MoneyApp

struct NetWorthTests {
    func gbp(_ pence: Int) -> Money { Money(minorUnits: pence, currencyCode: "GBP") }

    @Test("Cards + things + owed to you − you owe; settled debts don't count")
    func total() {
        let debts = [
            Debt(person: "Aisha", amount: gbp(4_000), direction: .owedToMe),
            Debt(person: "Tom", amount: gbp(2_500), direction: .iOwe),
            Debt(person: "Old", amount: gbp(99_900), direction: .iOwe, settledOn: .now),
        ]
        let worth = NetWorth.compute(
            cardBalances: [gbp(100_000), gbp(-20_000)],
            things: [OwnedThing(name: "Savings", value: gbp(250_000))],
            debts: debts,
            currencyCode: "GBP"
        )
        #expect(worth.cards == 80_000)
        #expect(worth.things == 250_000)
        #expect(worth.owedToYou == 4_000)
        #expect(worth.youOwe == 2_500)
        #expect(worth.total == 331_500)
        #expect(worth.skippedOtherCurrency == 0)
    }

    @Test("Other currencies are skipped and counted until exchange rates exist")
    func otherCurrencies() {
        let worth = NetWorth.compute(
            cardBalances: [gbp(1_000), Money(minorUnits: 5_000, currencyCode: "EUR")],
            things: [],
            debts: [],
            currencyCode: "GBP"
        )
        #expect(worth.total == 1_000)
        #expect(worth.skippedOtherCurrency == 1)
    }
}

@MainActor
struct DebtsDontTouchTheDailyNumberTests {
    @Test("Lending is never money out: today's number is unchanged")
    func lendingIsNotSpending() {
        let store = MoneyStore.sample()
        let before = store.allowance
        store.upsertDebt(Debt(person: "Sam", amount: Money(minorUnits: 50_000, currencyCode: "GBP"), direction: .owedToMe))
        #expect(store.allowance == before)
    }

    @Test("Deleting a card removes its payments but never the last card")
    func deleteCard() {
        let store = MoneyStore.sample()
        let cash = store.cards[2]
        store.deleteCard(id: cash.id)
        #expect(!store.cards.contains { $0.id == cash.id })
        #expect(!store.payments.contains { $0.cardID == cash.id })

        while store.cards.count > 1 { store.deleteCard(id: store.cards[0].id) }
        store.deleteCard(id: store.cards[0].id)
        #expect(store.cards.count == 1)
    }

    @Test("Card editor keeps only 4 digits")
    func lastFour() {
        let model = CardEditorModel(card: nil, defaultCurrency: "GBP")
        model.lastFour = "12a3456"
        #expect(model.lastFour == "1234")
        model.name = "  "
        #expect(!model.canSave)
    }

    @Test("Chart periods step back by the plan's length")
    func chartPeriods() {
        let calendar = Calendar(identifier: .gregorian)
        let start = calendar.date(from: DateComponents(year: 2026, month: 11, day: 1)) ?? .now
        let end = calendar.date(byAdding: .day, value: 30, to: start) ?? .now
        let plan = SpendingPlan(limit: Money(minorUnits: 100, currencyCode: "GBP"), start: start, end: end)
        let previous = ChartsModel.interval(offset: -1, plan: plan, calendar: calendar)
        #expect(previous.end == start)
        #expect(calendar.dateComponents([.day], from: previous.start, to: previous.end).day == 30)
    }
}
