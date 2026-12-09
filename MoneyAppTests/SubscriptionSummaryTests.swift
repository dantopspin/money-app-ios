import Foundation
import Testing
@testable import MoneyApp

@MainActor
struct SubscriptionSummaryTests {
    private let calendar = Calendar(identifier: .gregorian)

    @Test func recurrenceAndTotalsDoNotDuplicateBills() throws {
        let today = calendar.startOfDay(for: .now)
        let end = try #require(calendar.date(byAdding: .month, value: 12, to: today))
        let monthly = Bill(name: "Monthly", amount: Money(minorUnits: 1000, currencyCode: "GBP"), dueDate: today, isSubscription: true)
        let yearly = Bill(name: "Annual", amount: Money(minorUnits: 12000, currencyCode: "GBP"), dueDate: today, repeats: .yearly, isSubscription: true)
        let rent = Bill(name: "Rent", amount: Money(minorUnits: 50000, currencyCode: "GBP"), dueDate: today)
        let bills = CycleRoller.materialize([monthly, yearly, rent], before: end, calendar: calendar)
        let summary = SubscriptionSummary(bills: bills, today: today, currencyCode: "GBP", rates: nil)
        #expect(summary.active.count == 2)
        #expect(summary.monthly?.minorUnits == 2000)
        #expect(summary.annual?.minorUnits == 24000)
        #expect(bills.filter { $0.recurringID == monthly.id }.allSatisfy { $0.isSubscription == true })
        let decoded = try JSONDecoder().decode([Bill].self, from: JSONEncoder().encode(bills))
        #expect(decoded == bills)
    }

    @Test func cancellationAndScheduleEditingPreserveHistory() throws {
        let today = calendar.startOfDay(for: .now)
        let end = try #require(calendar.date(byAdding: .month, value: 2, to: today))
        var snapshot = MoneySnapshot.empty(currencyCode: "GBP", now: today, calendar: calendar)
        snapshot.plan.end = end
        let store = MoneyStore(snapshot: snapshot, now: today, calendar: calendar)
        let bill = Bill(name: "Streaming", amount: Money(minorUnits: 1000, currencyCode: "GBP"), dueDate: today, isSubscription: true)
        #expect(store.addBill(bill))
        let replacement = Bill(name: "Streaming", amount: Money(minorUnits: 2000, currencyCode: "GBP"), dueDate: today, isSubscription: true)
        #expect(store.replaceBillSeries(bill, with: replacement))
        #expect(SubscriptionSummary(bills: store.bills, today: today, currencyCode: "GBP", rates: nil).monthly?.minorUnits == 2000)
        #expect(store.stopBillSeries(replacement))
        #expect(SubscriptionSummary(bills: store.bills, today: today, currencyCode: "GBP", rates: nil).active.isEmpty)
    }

    @Test func intervalsAndMissingRates() {
        let today = Date.now
        let frequencies: [(Bill.Repeat, Int)] = [(.weekly, 52), (.everyTwoWeeks, 26), (.monthly, 12), (.everyThreeMonths, 4), (.yearly, 1)]
        for (interval, multiplier) in frequencies {
            let bill = Bill(name: "Test", amount: Money(minorUnits: 1200, currencyCode: "GBP"), dueDate: today, repeats: interval, isSubscription: true)
            let summary = SubscriptionSummary(bills: [bill], today: today, currencyCode: "GBP", rates: nil)
            #expect(summary.annual?.minorUnits == 1200 * multiplier)
            #expect(summary.monthly?.minorUnits == 100 * multiplier)
        }
        let foreign = Bill(name: "Foreign", amount: Money(minorUnits: 100, currencyCode: "USD"), dueDate: today, isSubscription: true)
        #expect(SubscriptionSummary(bills: [foreign], today: today, currencyCode: "GBP", rates: nil).monthly == nil)
    }

    @Test func hundredsOfOccurrencesStillCountOnce() throws {
        let today = calendar.startOfDay(for: .now)
        let end = try #require(calendar.date(byAdding: .year, value: 5, to: today))
        let bill = Bill(name: "Weekly", amount: Money(minorUnits: 1200, currencyCode: "GBP"), dueDate: today, repeats: .weekly, isSubscription: true)
        let bills = CycleRoller.materialize([bill], before: end, calendar: calendar)
        #expect(bills.count > 250)
        for _ in 0..<500 {
            let summary = SubscriptionSummary(bills: bills, today: today, currencyCode: "GBP", rates: nil)
            #expect(summary.active.count == 1)
            #expect(summary.annual?.minorUnits == 62400)
        }
    }
}
