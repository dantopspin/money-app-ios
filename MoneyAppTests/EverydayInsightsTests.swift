import Foundation
import Testing
@testable import MoneyApp

struct EverydayInsightsTests {
    @Test func transfersExcludedAndMissingRatesNotInvented() {
        let start = Date(timeIntervalSince1970: 1_000)
        let card = UUID()
        let expense = Payment(amount: Money(minorUnits: 500, currencyCode: "GBP"), category: .groceries, cardID: card, date: start)
        let income = Payment(kind: .moneyIn, amount: Money(minorUnits: 900, currencyCode: "GBP"), category: .income, cardID: card, date: start)
        let move = Payment(kind: .move, amount: Money(minorUnits: 100, currencyCode: "GBP"), category: .other, cardID: card, date: start)
        let foreign = Payment(amount: Money(minorUnits: 500, currencyCode: "USD"), category: .groceries, cardID: card, date: start)
        let totals = EverydayInsights.totals([expense, income, move, foreign], in: DateInterval(start: start, duration: 86_400), currency: "GBP")
        #expect(totals.out == 500)
        #expect(totals.income == 900)
        #expect(totals.unvalued == 1)
    }

    @Test func monthGridUsesCalendarDays() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.firstWeekday = 2
        let date = try #require(calendar.date(from: DateComponents(year: 2028, month: 2, day: 1)))
        let month = try #require(calendar.dateInterval(of: .month, for: date))
        let days = EverydayInsights.monthDays(month, calendar: calendar)
        #expect(days.compactMap { $0 }.count == 29)
        #expect(days.first == .some(nil))
        #expect(days.count == 30)
    }
}
