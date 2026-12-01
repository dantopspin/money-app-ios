import CloudKit
import Foundation
import Testing
@testable import MoneyApp

struct RateTableTests {
    let table = RateTable(base: "USD", rates: ["GBP": Decimal(string: "0.8") ?? 0, "EUR": Decimal(string: "0.9") ?? 0, "KZT": 500, "JPY": 150], updatedAt: .now)

    @Test("Cross rates go through the base")
    func crossRates() {
        #expect(table.rate(from: "USD", to: "USD") == 1)
        #expect(table.rate(from: "GBP", to: "USD") == Decimal(string: "1.25"))
        #expect(table.convert(Money(minorUnits: 1_000, currencyCode: "EUR"), to: "GBP")?.minorUnits == 889)
        #expect(table.convert(Money(minorUnits: 50_000, currencyCode: "KZT"), to: "GBP")?.minorUnits == 80)
    }

    @Test("Target currency's own decimals")
    func decimals() {
        #expect(table.convert(Money(minorUnits: 1_000, currencyCode: "USD"), to: "JPY")?.minorUnits == 1_500)
    }

    @Test("Nonpositive exchange rates never become usable conversions")
    func rejectsInvalidRates() {
        let invalid = RateTable(base: "USD", rates: ["GBP": 0, "EUR": -1], updatedAt: .now)
        #expect(invalid.rate(from: "USD", to: "GBP") == nil)
        #expect(invalid.rate(from: "USD", to: "EUR") == nil)
        #expect(invalid.rate(from: "EUR", to: "USD") == nil)
    }

    @Test("Unknown currencies give nil, never a guess")
    func unknown() {
        #expect(table.rate(from: "XYZ", to: "GBP") == nil)
        #expect(table.convert(Money(minorUnits: 100, currencyCode: "XYZ"), to: "GBP") == nil)
    }
}

@MainActor
struct CurrencyConversionTests {
    func eurPayment(_ store: MoneyStore) -> Payment {
        Payment(amount: Money(minorUnits: 1_000, currencyCode: "EUR"), category: .eatingOut, cardID: store.cards[0].id, date: store.now)
    }

    @Test("A euro payment is fixed in pounds at today's rate and lowers the ring")
    func convertsOnSave() {
        let store = MoneyStore.sample()
        store.rates = RateTable(base: "GBP", rates: ["EUR": Decimal(string: "1.25") ?? 0], updatedAt: .now)
        let before = store.allowance.remainingToday
        store.save(eurPayment(store))
        let saved = store.payments.last
        #expect(saved?.planAmount == Money(minorUnits: 800, currencyCode: "GBP"))
        #expect(saved?.planRate == Decimal(string: "0.8"))
        #expect(store.allowance.remainingToday == before - 800)
    }

    @Test("Without rates the payment waits instead of counting 1:1")
    func pendingWithoutRates() {
        let store = MoneyStore.sample()
        store.rates = nil
        let before = store.allowance.remainingToday
        store.save(eurPayment(store))
        #expect(store.pendingConversionCount == 1)
        #expect(store.allowance.remainingToday == before)
    }

    @Test("Net worth converts other currencies when a rate exists")
    func netWorthConverts() {
        let rates = RateTable(base: "GBP", rates: ["EUR": 2], updatedAt: .now)
        let worth = NetWorth.compute(
            cardBalances: [Money(minorUnits: 1_000, currencyCode: "GBP"), Money(minorUnits: 1_000, currencyCode: "EUR")],
            things: [],
            debts: [],
            currencyCode: "GBP"
        ) { rates.convert($0, to: "GBP") }
        #expect(worth.total == 1_500)
        #expect(worth.skippedOtherCurrency == 0)
    }
}

struct WidgetSnapshotTests {
    @Test("At midnight the widget switches to tomorrow's number on its own")
    func rollsOver() throws {
        let calendar = Calendar(identifier: .gregorian)
        let today = try #require(calendar.date(from: DateComponents(year: 2026, month: 11, day: 17)))
        var snapshot = WidgetSnapshot.placeholder
        snapshot.day = today
        snapshot.remainingToday = -400
        snapshot.tomorrowAmount = 5_051
        let tomorrow = try #require(calendar.date(byAdding: .day, value: 1, to: today))
        let next = snapshot.rolledOver(to: tomorrow, calendar: calendar)
        #expect(next.remainingToday == 5_051)
        #expect(next.dailyAmount == 5_051)
        #expect(!next.isOver)
        #expect(next.daysUntilPayday == snapshot.daysUntilPayday - 1)
        #expect(snapshot.rolledOver(to: today, calendar: calendar) == snapshot)
    }

    @MainActor
    @Test("The app's widget numbers match the daily number")
    func matchesAllowance() {
        let store = MoneyStore.sample()
        let snapshot = store.widgetSnapshot
        #expect(snapshot.dailyAmount == 5_385)
        #expect(snapshot.remainingToday == 4_185)
        #expect(snapshot.nextBillName == "Rent")
        #expect(snapshot.format(4_185, locale: Locale(identifier: "en_GB")) == "£41.85")
    }
}

struct CloudRecordsTests {
    let zoneID = CKRecordZone.ID(zoneName: "SharedPlan", ownerName: CKCurrentUserDefaultName)

    @Test("A payment survives the trip through CloudKit, with who added it")
    func paymentRoundTrip() throws {
        let payment = Payment(
            amount: Money(minorUnits: 1_000, currencyCode: "EUR"),
            planAmount: Money(minorUnits: 860, currencyCode: "GBP"),
            category: .eatingOut,
            cardID: UUID(),
            note: "Dinner",
            date: Date(timeIntervalSince1970: 1_800_000_000)
        )
        let record = CloudRecords.record(for: payment, addedBy: "Aisha", zoneID: zoneID)
        let back = try #require(CloudRecords.payment(from: record, remoteCardID: SharedPlanService.remoteCardID))
        #expect(back.id == payment.id)
        #expect(back.amount == payment.amount)
        #expect(back.planAmount == payment.planAmount)
        #expect(back.addedBy == "Aisha")
        #expect(back.cardID == SharedPlanService.remoteCardID)
        #expect(back.planRate == Decimal(string: "0.86"))
    }

    @Test("The plan survives the trip too")
    func planRoundTrip() throws {
        let plan = SpendingPlan(limit: Money(minorUnits: 200_000, currencyCode: "GBP"), start: Date(timeIntervalSince1970: 1_800_000_000), end: Date(timeIntervalSince1970: 1_802_592_000))
        let back = try #require(CloudRecords.plan(from: CloudRecords.record(for: plan, name: "Ours", zoneID: zoneID)))
        #expect(back.limit == plan.limit)
        #expect(back.start == plan.start)
        #expect(back.end == plan.end)
    }

    @Test("Signatures change only when the payment changes")
    func signatures() {
        var payment = Payment(amount: Money(minorUnits: 450, currencyCode: "GBP"), category: .eatingOut, cardID: UUID(), note: "Coffee")
        let first = CloudRecords.signature(of: payment)
        #expect(CloudRecords.signature(of: payment) == first)
        payment.note = "Coffee and cake"
        #expect(CloudRecords.signature(of: payment) != first)
    }
}

@MainActor
struct PillGeometryTests {
    @Test("Text end gets r · (1 − π/4) extra: about 4.7 pt on a 44 pt pill")
    func roundedEndCorrection() {
        let inset = PillLabel.textInset(height: 44, base: 12)
        #expect(abs(inset - (12 + 22 * (1 - Double.pi / 4))) < 0.0001)
        #expect(abs(inset - 16.72) < 0.01)
    }
}

/// What the save guard may and may not reject.
///
/// `validatedPayment` once required a card's currency to equal the payment's.
/// That rejected every foreign-currency spend — the ordinary case abroad, and
/// the one the plan's conversion is for — so the four tests above failed and
/// `pendingConversionCount` could never rise above zero. These lock in both
/// halves of the narrower rule.
@MainActor
struct PaymentValidationTests {
    @Test("A foreign spend saves on a home-currency card")
    func foreignSpendIsAccepted() throws {
        let store = MoneyStore.sample()
        store.rates = RateTable(base: "GBP", rates: ["EUR": Decimal(string: "1.25") ?? 0], updatedAt: .now)
        let card = try #require(store.cards.first)
        #expect(card.currencyCode == store.currencyCode)
        let saved = store.save(Payment(amount: Money(minorUnits: 1_000, currencyCode: "EUR"), category: .eatingOut, cardID: card.id, date: store.now))
        #expect(saved)
        #expect(store.payments.last?.planAmount == Money(minorUnits: 800, currencyCode: store.currencyCode))
    }

    @Test("A move cannot take a currency the card does not hold")
    func mismatchedMoveIsRejected() throws {
        let store = MoneyStore.sample()
        let from = try #require(store.cards.first)
        let to = try #require(store.cards.last)
        #expect(from.id != to.id)
        let move = Payment(kind: .move, amount: Money(minorUnits: 1_000, currencyCode: "EUR"), category: .other, cardID: from.id, date: store.now, destinationCardID: to.id, destinationAmount: Money(minorUnits: 1_000, currencyCode: to.currencyCode))
        #expect(!store.save(move))
        #expect(store.payments.contains { $0.id == move.id } == false)
    }
}
