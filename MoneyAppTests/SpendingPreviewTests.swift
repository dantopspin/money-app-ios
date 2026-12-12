import Foundation
import Testing
@testable import MoneyApp

struct SpendingPreviewTests {
    let cal = Calendar(identifier: .gregorian)
    let date = Date(timeIntervalSince1970: 1_800_000_000)
    let id = UUID()
    func money(_ value: Int) -> Money { Money(minorUnits: value, currencyCode: "USD") }
    func payment(_ date: Date, note: String = "Coffee") -> Payment {
        Payment(amount: money(100), category: .other, cardID: id, note: note, date: date)
    }

    @Test func matchesActualAllowanceWithoutChangingPace() throws {
        let start = cal.startOfDay(for: date)
        let end = try #require(cal.date(byAdding: .day, value: 3, to: start))
        var plan = SpendingPlan(limit: money(1200), start: start, end: end)
        plan.setAside = 200
        let bills = [Bill(name: "Rent", amount: money(300), dueDate: start)]
        let payments = [payment(date)]
        let allowance = AllowanceCalculator.compute(plan: plan, payments: payments, bills: bills, now: date, calendar: cal)
        let forecast = PaydayForecast.compute(plan: plan, payments: payments, bills: bills, now: date, calendar: cal)
        let preview = try #require(SpendingPreview(amount: 100, allowance: allowance, forecast: forecast, setAside: 200))
        let actual = AllowanceCalculator.compute(plan: plan, payments: payments + [payment(date)], bills: bills, now: date, calendar: cal)
        #expect(preview.today == actual.remainingToday)
        #expect(preview.tomorrow == 250)
        #expect(preview.projectedLeft == 300)
        let large = try #require(SpendingPreview(amount: 850, allowance: allowance, forecast: forecast, setAside: 200))
        #expect(large.shortfall == 50)
        #expect(large.reserveAtRisk == 200)
        #expect(payments.count == 1)
    }

    @Test func noInventedTomorrowOrMissingRatePrediction() {
        var allowance = DailyAllowance(dailyAmount: 300, spentToday: 50, daysLeft: 1, tomorrowAmount: nil)
        let forecast = PaydayForecast(projectedLeft: 250, everydayPace: 50, trackedDays: 1, afterBills: 250)
        #expect(SpendingPreview(amount: 50, allowance: allowance, forecast: forecast, setAside: 0)?.tomorrow == nil)
        allowance.isEstimate = true
        #expect(SpendingPreview(amount: 50, allowance: allowance, forecast: forecast, setAside: 0) == nil)
    }

    @Test func duplicatesRespectAccountDayAndIdentity() throws {
        let item = payment(date)
        #expect(!item.hasLikelyDuplicate(in: [item], calendar: cal))
        #expect(item.hasLikelyDuplicate(in: [payment(date, note: " COFFEE ")], calendar: cal))
        var other = payment(date)
        other.cardID = UUID()
        #expect(!item.hasLikelyDuplicate(in: [other], calendar: cal))
        let tomorrow = try #require(cal.date(byAdding: .day, value: 1, to: date))
        #expect(!item.hasLikelyDuplicate(in: [payment(tomorrow)], calendar: cal))
        #expect(!payment(date, note: "").hasLikelyDuplicate(in: [payment(date.addingTimeInterval(180), note: "")], calendar: cal))
    }

    @Test func monthEndKeepsNextMonthsBillsSeparate() throws {
        let start = try #require(cal.date(from: DateComponents(year: 2024, month: 2, day: 28)))
        let march = try #require(cal.date(byAdding: .day, value: 2, to: start))
        let end = try #require(cal.date(byAdding: .day, value: 5, to: start))
        let plan = SpendingPlan(limit: money(1000), start: start, end: end)
        let forecast = PaydayForecast.compute(plan: plan, payments: [payment(start)],
            bills: [Bill(name: "Rent", amount: money(400), dueDate: march)], now: start, calendar: cal)
        #expect(forecast.monthEndLeft == 800)
        #expect(forecast.projectedLeft == 100)
    }

    @Test func recapCountsOnlyEligibleEntries() {
        var grocery = payment(date)
        grocery.category = .groceries
        var receipt = grocery
        receipt.attachmentFilename = "sample.jpg"
        let totals = EverydayInsights.totals([grocery, receipt], in: DateInterval(start: date, duration: 10), currency: "USD")
        #expect(totals.groceryEntries == 1)
        #expect(totals.everydayEntries == 1)
        #expect(totals.out == 200)
    }

    @MainActor @Test func sameCountMerchantEditsInvalidateSuggestions() {
        let model = AddPaymentModel(editing: nil, currencyCode: "USD")
        var payments = [payment(date), payment(date), payment(date)]
        payments[1].date = date.addingTimeInterval(10)
        payments[1].category = .shopping
        model.note = "Coffee"
        model.suggestCategory(from: payments, revision: 1)
        #expect(model.suggestedCategory == .shopping)
        payments[1].category = .groceries
        model.suggestCategory(from: payments, revision: 2)
        #expect(model.suggestedCategory == .groceries)
    }

    @MainActor @Test func largeHistoryPreview() {
        let store = HistoryScanBenchmarks().store(payments: 100_000)
        let clock = ContinuousClock()
        let forecast = clock.measure { _ = store.forecast }
        let recap = clock.measure { _ = store.financialRecapTotals(weekly: true) }
        _ = store.allowance
        let initial = store.payments.count
        var result: SpendingPreview?
        let cached = clock.measure {
            for amount in 0..<1000 {
                result = SpendingPreview(amount: amount, allowance: store.allowance,
                    forecast: store.forecast, setAside: store.plan.setAside ?? 0)
            }
        }
        #expect(result?.today == store.allowance.remainingToday - 999)
        #expect(store.payments.count == initial)
        #expect(cached < .seconds(2))
        print("100k forecast, recap, 1000 cached previews", forecast, recap, cached)
    }

    @Test func quarterlyAndLeapMonthRenewals() throws {
        func day(_ year: Int, _ month: Int, _ day: Int) throws -> Date {
            try #require(cal.date(from: DateComponents(year: year, month: month, day: day)))
        }
        let today = try day(2024, 3, 1)
        let monthly = try [day(2023,12,31), day(2024,1,31), day(2024,2,29)].map { payment($0) }
        let march = try day(2024,3,31)
        #expect(RecurringSuggestions.candidates(payments: monthly, bills: [], today: today, calendar: cal).first?.nextDue == march)
        let quarterly = try [day(2023,8,31), day(2023,11,30), day(2024,2,29)].map { payment($0) }
        #expect(RecurringSuggestions.candidates(payments: quarterly, bills: [], today: today, calendar: cal).first?.repeats == .everyThreeMonths)
    }
}
