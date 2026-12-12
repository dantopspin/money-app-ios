import Foundation
import Testing
@testable import MoneyApp

@MainActor
struct PlanningInsightsTests {
    private let card = UUID()
    private func usd(_ units: Int) -> Money { Money(minorUnits: units, currencyCode: "USD") }

    @Test func shiftedWeekendAndPriceChange() throws {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = .gmt
        cal.locale = Locale(identifier: "en_US")
        func day(_ month: Int, _ day: Int) throws -> Date {
            try #require(cal.date(from: DateComponents(year: 2025, month: month, day: day)))
        }
        // March 1 was Saturday and the charge posted on Monday.
        let dates = try [day(1,1), day(2,1), day(3,3)]
        let today = try day(3,5)
        func find(_ prices: [Int]) -> [RecurringSuggestions.Candidate] {
            let expenses = zip(dates, prices).map {
                Payment(amount: usd($0.1), category: .fun, cardID: card, note: "Cinema", date: $0.0)
            }
            return RecurringSuggestions.candidates(payments: expenses, bills: [], today: today, calendar: cal)
        }
        let renewal = try #require(find([1299,1299,1599]).first)
        let due = try day(4,1)
        #expect(renewal.nextDue == due)
        #expect(renewal.amount == usd(1599))
        #expect(renewal.previousPrice == usd(1299))
        #expect(find([100,105,102]).first?.varies == true)
        #expect(find([100,500,100]).isEmpty)
        let change = SubscriptionPriceChange.Change(previous: usd(1299), upcoming: usd(1599))
        #expect(change.annualDifference(interval: .monthly) == usd(3600))
    }

    @Test func duplicateSeriesAreOnlyFlagged() {
        let one = Bill(name: "Video", amount: usd(500), dueDate: .now, repeats: .monthly, isSubscription: true)
        let two = Bill(name: " VIDEO ", amount: usd(500), dueDate: .now, repeats: .monthly, isSubscription: true)
        let year = Bill(name: "Video", amount: usd(500), dueDate: .now, repeats: .yearly, isSubscription: true)
        #expect(SubscriptionPriceChange.possibleDuplicates([one, one]).isEmpty)
        #expect(SubscriptionPriceChange.possibleDuplicates([one, two, year]) == [one.id, two.id])
    }
    @Test func delayExtendsBillsAndSavingsWithoutWriting() throws {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = .gmt
        let start = Date(timeIntervalSince1970: 1_735_689_600)
        let end = try #require(cal.date(byAdding: .day, value: 7, to: start))
        let plan = SpendingPlan(limit: usd(70000), start: start, end: end)
        let bill = Bill(name: "Gym", amount: usd(5000), dueDate: end, repeats: .weekly)
        let snapshot = MoneySnapshot(cards: [], payments: [], bills: [bill], plan: plan, checkItems: [])
        let store = MoneyStore(snapshot: snapshot, now: start, calendar: cal)
        let before = store.bills
        #expect(store.delayedBillCost(days: 0) == 0)
        #expect(store.delayedBillCost(days: 7) == 5000)
        #expect(store.delayedBillCost(days: 8) == 10000)
        let forecast = PaydayForecast(projectedLeft: 64000, everydayPace: 1000, trackedDays: 8, afterBills: 70000)
        let preview = try #require(SpendingPreview(amount: 2000, allowance: store.allowance, forecast: forecast,
                                                  setAside: 0, extraSavings: 5000, delay: 3, extraBills: 5000))
        #expect(preview.today == 4000)
        #expect(preview.afterBills == 58000)
        #expect(preview.projectedLeft == 49000)
        #expect(preview.tomorrow == 6444)
        #expect(store.plan == plan && store.bills == before && store.payments.isEmpty)
        store.rates = nil
        store.bills[0].amount = Money(minorUnits: 5000, currencyCode: "EUR")
        #expect(store.delayedBillCost(days: 7) == nil)
    }
}
