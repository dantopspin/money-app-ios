import Foundation
import Testing
@testable import MoneyApp

@MainActor
struct SubscriptionPriceChangeTests {
    let calendar = Calendar(identifier: .gregorian)
    let today = Date(timeIntervalSince1970: 1_800_000_000)

    private func bill(_ amount: Int, on date: Date, currency: String = "GBP", repeats: Bill.Repeat = .monthly) -> Bill {
        Bill(name: "Streaming", amount: Money(minorUnits: amount, currencyCode: currency), dueDate: date, repeats: repeats, isSubscription: true)
    }

    @Test func editedSeriesRetainsExplicitPriceHistory() throws {
        let start = calendar.startOfDay(for: today)
        let previousDate = try #require(calendar.date(byAdding: .month, value: -1, to: start))
        var paid = bill(1000, on: previousDate)
        paid.paidOn = previousDate
        var next = bill(1000, on: start)
        next.seriesID = paid.id
        next.scheduleAnchor = previousDate
        next.occurrenceIndex = 1
        var snapshot = MoneySnapshot.empty(currencyCode: "GBP", now: start, calendar: calendar)
        snapshot.bills = [paid, next]
        let store = MoneyStore(snapshot: snapshot, now: start, calendar: calendar)
        let replacement = bill(1500, on: start)
        #expect(store.replaceBillSeries(next, with: replacement))
        let summary = SubscriptionSummary(bills: store.bills, today: start, currencyCode: "GBP", rates: nil, calendar: calendar)
        let changes = SubscriptionPriceChange.changes(for: summary.active, history: store.bills)
        #expect(changes[paid.id]?.previous.minorUnits == 1000)
        #expect(changes[paid.id]?.upcoming.minorUnits == 1500)
        #expect(changes[paid.id]?.increased == true)
        let roundTrip = try JSONDecoder().decode([Bill].self, from: JSONEncoder().encode(store.bills))
        #expect(roundTrip == store.bills)
        #expect(roundTrip.filter { $0.recurringID == replacement.id }.allSatisfy { $0.subscriptionIdentity == paid.id })
    }

    @Test func differentCurrencyIntervalOrUnrelatedMerchantDoesNotCompare() throws {
        let start = calendar.startOfDay(for: today)
        let yesterday = try #require(calendar.date(byAdding: .day, value: -1, to: start))
        var paid = bill(1000, on: yesterday)
        paid.paidOn = yesterday
        let unrelated = bill(1500, on: start)
        var foreign = bill(1500, on: start, currency: "USD")
        foreign.subscriptionLineageID = paid.id
        var annual = bill(1500, on: start, repeats: .yearly)
        annual.subscriptionLineageID = paid.id
        #expect(SubscriptionPriceChange.changes(for: [unrelated, foreign, annual], history: [paid]).isEmpty)
    }

    @Test func latestPaidPriceAndDecrease() throws {
        let start = calendar.startOfDay(for: today)
        let yesterday = try #require(calendar.date(byAdding: .day, value: -1, to: start))
        let before = try #require(calendar.date(byAdding: .month, value: -1, to: start))
        var old = bill(1000, on: before)
        old.paidOn = before
        var paid = bill(2000, on: yesterday)
        paid.paidOn = yesterday
        paid.subscriptionLineageID = old.id
        var next = bill(1500, on: start)
        next.subscriptionLineageID = old.id
        #expect(SubscriptionPriceChange.changes(for: [next], history: [old, paid])[old.id]?.increased == false)
        next.amount = paid.amount
        #expect(SubscriptionPriceChange.changes(for: [next], history: [old, paid]).isEmpty)
    }
}
