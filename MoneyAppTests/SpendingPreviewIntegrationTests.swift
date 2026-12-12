import Foundation
import Testing
@testable import MoneyApp

/// The preview against the app's own figures, and the rules around it.
struct SpendingPreviewIntegrationTests {
    private struct Random: RandomNumberGenerator {
        var state: UInt64
        mutating func next() -> UInt64 {
            state &+= 0x9E37_79B9_7F4A_7C15
            var z = state
            z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
            z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
            return z ^ (z >> 31)
        }
    }

    private static let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/London")!
        return calendar
    }()

    private func usd(_ units: Int) -> Money { Money(minorUnits: units, currencyCode: "USD") }

    private func day(_ year: Int, _ month: Int, _ day: Int) throws -> Date {
        try #require(Self.calendar.date(from: DateComponents(year: year, month: month, day: day, hour: 10)))
    }

    @Test("A previewed purchase gives the figures the app shows once it's really made", arguments: 0..<300)
    func matchesRealPurchase(seed: Int) throws {
        var random = Random(state: UInt64(seed))
        let calendar = Self.calendar
        // Starts in March, so some cycles cross the clock change.
        let start = calendar.startOfDay(for: try day(2026, 3, 10 + Int.random(in: 0..<15, using: &random)))
        let length = Int.random(in: 1...35, using: &random)
        let elapsed = Int.random(in: 0..<length, using: &random)
        func date(_ offset: Int, hour: Int) -> Date {
            let midnight = calendar.date(byAdding: .day, value: offset, to: start)!
            return calendar.date(bySettingHour: hour, minute: 0, second: 0, of: midnight)!
        }
        var plan = SpendingPlan(limit: usd(.random(in: 0...500_000, using: &random)), start: start,
                                end: calendar.date(byAdding: .day, value: length, to: start)!)
        plan.setAside = Bool.random(using: &random) ? .random(in: 0...plan.limit.minorUnits, using: &random) : nil
        let now = date(elapsed, hour: 15)
        let card = UUID()
        var bills: [Bill] = []
        var payments: [Payment] = []
        for index in 0..<Int.random(in: 0...6, using: &random) {
            var bill = Bill(name: "Bill \(index)", amount: usd(.random(in: 1...60_000, using: &random)),
                            dueDate: date(.random(in: -2..<length, using: &random), hour: 9))
            if Bool.random(using: &random) {
                let paid = date(.random(in: 0...elapsed, using: &random), hour: 12)
                bill.paidOn = paid
                payments.append(Payment(amount: bill.amount, category: .bills, cardID: card, date: paid, billID: bill.id))
            }
            bills.append(bill)
        }
        for _ in 0..<Int.random(in: 0...20, using: &random) {
            payments.append(Payment(amount: usd(.random(in: 1...20_000, using: &random)), category: .other, cardID: card,
                                    date: date(.random(in: 0..<length, using: &random), hour: 11)))
        }
        let amount = Int.random(in: 0...100_000, using: &random)
        func allowance(_ payments: [Payment], at now: Date) -> DailyAllowance {
            AllowanceCalculator.compute(plan: plan, payments: payments, bills: bills, now: now, calendar: calendar)
        }
        let forecast = PaydayForecast.compute(plan: plan, payments: payments, bills: bills, now: now, calendar: calendar)
        let preview = try #require(SpendingPreview(amount: amount, allowance: allowance(payments, at: now), forecast: forecast,
                                                   setAside: plan.setAside ?? 0))
        let bought = payments + (amount > 0 ? [Payment(amount: usd(amount), category: .other, cardID: card, date: now)] : [])

        #expect(preview.today == allowance(bought, at: now).remainingToday)
        if elapsed + 1 < length {
            #expect(preview.tomorrow == allowance(bought, at: date(elapsed + 1, hour: 0)).dailyAmount)
        } else {
            #expect(preview.tomorrow == nil)
        }
        let after = PaydayForecast.compute(plan: plan, payments: bought, bills: bills, now: now, calendar: calendar)
        #expect(preview.afterBills == after.afterBills)
        // What's missing is either covered by the reserve or still needed, never both or neither.
        #expect(preview.reserveAtRisk + preview.shortfall == max(0, -preview.afterBills))
        #expect(preview.reserveAtRisk <= plan.setAside ?? 0)
    }

    private func payments(_ dates: [Date]) -> [Payment] {
        let card = UUID()
        return dates.map { Payment(amount: usd(999), category: .other, cardID: card, note: "Netflix", date: $0) }
    }

    @Test("A renewal that once landed on the 31st isn't moved a month away")
    func renewalAroundMonthEnd() throws {
        // Due on the 1st; January's was taken a day early.
        let dates = try [day(2026, 1, 31), day(2026, 3, 1), day(2026, 4, 1)]
        let next = RecurringSuggestions.candidates(payments: payments(dates), bills: [], today: try day(2026, 4, 2), calendar: Self.calendar).first
        #expect(try Self.calendar.isDate(#require(next).nextDue, inSameDayAs: day(2026, 5, 1)))
    }

    @Test("A renewal on the 31st comes back to it after a short month")
    func renewalOnMonthEnd() throws {
        let dates = try [day(2026, 2, 28), day(2026, 3, 31), day(2026, 4, 30)]
        let next = RecurringSuggestions.candidates(payments: payments(dates), bills: [], today: try day(2026, 5, 2), calendar: Self.calendar).first
        #expect(try Self.calendar.isDate(#require(next).nextDue, inSameDayAs: day(2026, 5, 31)))
    }

    @Test("A renewal that drifts by a day is still found")
    func renewalWithDrift() throws {
        // Tuesday 10 March, Saturday 11 April, Monday 11 May.
        let dates = try [day(2026, 3, 10), day(2026, 4, 11), day(2026, 5, 11)]
        let next = RecurringSuggestions.candidates(payments: payments(dates), bills: [], today: try day(2026, 5, 12), calendar: Self.calendar).first
        #expect(try Self.calendar.isDate(#require(next).nextDue, inSameDayAs: day(2026, 6, 11)))
    }

    @Test("Paying off a credit card never counts the same purchase twice", arguments: 0..<300)
    func creditCardPayoff(seed: Int) throws {
        var random = Random(state: UInt64(seed) &+ 7_000)
        let calendar = Self.calendar
        let start = calendar.startOfDay(for: try day(2026, 3, 20))
        let opening = 500_000
        let cash = Card(name: "Cash", currencyCode: "USD", tint: .ink, openingBalance: opening, isSpendable: true)
        let credit = Card(name: "Credit", currencyCode: "USD", tint: .ink, openingBalance: 0, isSpendable: false)
        let plan = SpendingPlan(limit: usd(opening), start: start, end: calendar.date(byAdding: .day, value: 30, to: start)!, cycleOpeningCash: opening)
        var payments: [Payment] = []
        var inHand = opening
        var owed = 0
        for minute in 1...Int.random(in: 2...25, using: &random) {
            let date = start.addingTimeInterval(Double(minute) * 3_600)
            let amount = Int.random(in: 1...9_000, using: &random)
            switch Int.random(in: 0...2, using: &random) {
            case 0:
                payments.append(Payment(amount: usd(amount), category: .other, cardID: cash.id, date: date))
                inHand -= amount
            case 1:
                payments.append(Payment(amount: usd(amount), category: .other, cardID: credit.id, date: date))
                owed += amount
            default:
                guard owed > 0 else { continue }
                let paid = min(amount, owed)
                payments.append(Payment(kind: .move, amount: usd(paid), category: .other, cardID: cash.id, date: date,
                                        destinationCardID: credit.id, destinationAmount: usd(paid)))
                inHand -= paid
                owed -= paid
            }
        }
        // Order in the file doesn't matter, only the dates.
        payments.shuffle(using: &random)
        let limit = try #require(CycleRoller.limit(for: plan, payments: payments, cards: [cash, credit]))
        // What's left to plan with is the money in hand, less what's still owed on the card.
        #expect(limit.minorUnits - payments.filter(\.isSpending).sum == inHand - owed)
    }
}
