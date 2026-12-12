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
}
