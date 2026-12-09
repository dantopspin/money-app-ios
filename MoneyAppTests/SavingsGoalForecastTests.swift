import Foundation
import Testing
@testable import MoneyApp

struct SavingsGoalForecastTests {
    let calendar: Calendar = {
        var value = Calendar(identifier: .gregorian)
        value.timeZone = .gmt
        return value
    }()
    let today = Date(timeIntervalSince1970: 1_800_000_000)
    private func money(_ units: Int) -> Money { Money(minorUnits: units, currencyCode: "GBP") }

    @Test func requiredContributionRoundsUpAndCapsAtRemaining() throws {
        let deadline = try #require(calendar.date(byAdding: .day, value: 90, to: today))
        let amount = SavingsGoalForecast.requiredMonthlyContribution(target: money(10000), balance: money(1000), today: today, deadline: deadline, calendar: calendar)
        #expect(amount?.minorUnits == 3044)
        let tomorrow = try #require(calendar.date(byAdding: .day, value: 1, to: today))
        #expect(SavingsGoalForecast.requiredMonthlyContribution(target: money(100), balance: money(99), today: today, deadline: tomorrow, calendar: calendar)?.minorUnits == 1)
        #expect(SavingsGoalForecast.requiredMonthlyContribution(target: money(100), balance: money(0), today: today, deadline: today, calendar: calendar) == nil)
    }

    @Test func paceRequiresPositiveNetAndSufficientObservation() throws {
        let expected = try #require(calendar.date(byAdding: .day, value: 90, to: calendar.startOfDay(for: today)))
        #expect(SavingsGoalForecast.completionDate(target: money(2000), balance: money(1000), netContributions: money(1000), observedDays: 90, today: today, calendar: calendar) == expected)
        #expect(SavingsGoalForecast.completionDate(target: money(2000), balance: money(1000), netContributions: money(-10), observedDays: 90, today: today, calendar: calendar) == nil)
        #expect(SavingsGoalForecast.completionDate(target: money(2000), balance: money(1000), netContributions: money(1000), observedDays: 29, today: today, calendar: calendar) == nil)
        #expect(SavingsGoalForecast.completionDate(target: money(Int.max), balance: money(0), netContributions: money(1), observedDays: 90, today: today, calendar: calendar) == nil)
    }

    @Test func contributionsExcludeIncomeAndNetWithdrawals() throws {
        let account = Card(name: "Savings", currencyCode: "GBP", tint: .violet, openingBalance: 500)
        let other = UUID()
        let date = try #require(calendar.date(byAdding: .day, value: -10, to: today))
        let into = Payment(kind: .move, amount: money(1000), category: .other, cardID: other, date: date, destinationCardID: account.id, destinationAmount: money(1000))
        let out = Payment(kind: .move, amount: money(200), category: .other, cardID: account.id, date: date, destinationCardID: other, destinationAmount: money(200))
        let income = Payment(kind: .moneyIn, amount: money(5000), category: .income, cardID: account.id, date: date)
        #expect(SavingsGoalForecast.recentContributions(card: account, payments: [into, out, income], today: today, calendar: calendar)?.minorUnits == 800)
    }
}
