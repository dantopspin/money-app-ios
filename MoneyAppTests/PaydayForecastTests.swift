import Foundation
import Testing
@testable import MoneyApp

struct PaydayForecastTests {
    let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        return calendar
    }()

    func day(_ offset: Int) -> Date {
        let start = calendar.date(from: DateComponents(year: 2026, month: 11, day: 17)) ?? .now
        return calendar.date(byAdding: .day, value: offset, to: start) ?? start
    }

    func gbp(_ pence: Int) -> Money { Money(minorUnits: pence, currencyCode: "GBP") }

    @Test("Early guess before 7 tracked days")
    func earlyGuess() {
        let plan = SpendingPlan(limit: gbp(100_000), start: day(-20), end: day(10))
        let payments = [Payment(amount: gbp(1_000), category: .fun, cardID: UUID(), date: day(-2))]
        let forecast = PaydayForecast.compute(plan: plan, payments: payments, bills: [], now: day(0), calendar: calendar)
        #expect(forecast.trackedDays == 3)
        #expect(forecast.isEarlyGuess)
    }

    @Test("Spending so far + unpaid bills + pace × days left after today")
    func projection() {
        let plan = SpendingPlan(limit: gbp(100_000), start: day(-9), end: day(10))
        let card = UUID()
        // £100 everyday spending over 10 tracked days → £10 a day.
        let payments = (0..<10).map { offset in
            Payment(amount: gbp(1_000), category: .groceries, cardID: card, date: day(-offset))
        }
        let bills = [Bill(name: "Rent", amount: gbp(50_000), dueDate: day(3))]
        let forecast = PaydayForecast.compute(plan: plan, payments: payments, bills: bills, now: day(0), calendar: calendar)
        #expect(forecast.trackedDays == 10)
        #expect(forecast.everydayPace == 1_000)
        // 1,000 − (100 + 500 + 10 × 9) = 310
        #expect(forecast.projectedLeft == 31_000)
        #expect(!forecast.isEarlyGuess)
    }
}
