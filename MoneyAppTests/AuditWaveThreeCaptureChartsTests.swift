import Foundation
import Testing
@testable import MoneyApp

@MainActor
struct AuditWaveThreeCaptureChartsTests {
    @Test("H6: AddPaymentModel(template:) preserves Income kind and incomeCategory")
    func templateInitPreservesIncomeKind() {
        let cardID = UUID()
        let income = Payment(
            kind: .moneyIn,
            amount: Money(minorUnits: 50_000, currencyCode: "GBP"),
            category: .income,
            cardID: cardID,
            note: "Freelance"
        )
        let model = AddPaymentModel(template: income)
        #expect(model.kind == .moneyIn)
        #expect(model.incomeCategory == .income)
        #expect(model.makePayment(currencyCode: "GBP")?.kind == .moneyIn)
        #expect(model.makePayment(currencyCode: "GBP")?.category == .income)
        #expect(model.cardID == cardID)
        #expect(model.note == "Freelance")
        #expect(model.input.minorUnits == 50_000)
    }

    @Test("H6: AddPaymentModel(template:) preserves Move kind, destinationCardID, and received amount")
    func templateInitPreservesMoveKind() {
        let source = UUID()
        let dest = UUID()
        let move = Payment(
            kind: .move,
            amount: Money(minorUnits: 10_000, currencyCode: "GBP"),
            category: .other,
            cardID: source,
            note: "Savings",
            destinationCardID: dest,
            destinationAmount: Money(minorUnits: 11_800, currencyCode: "EUR")
        )
        let model = AddPaymentModel(template: move)
        #expect(model.kind == .move)
        #expect(model.cardID == source)
        #expect(model.destinationCardID == dest)
        #expect(model.receivedMajor == Decimal(string: "118"))
    }

    @Test("M12: Clearing cross-currency received amount restores automatic FX quote updates")
    func clearingReceivedAmountRestoresAutoQuote() {
        let model = AddPaymentModel(editing: nil, currencyCode: "GBP")
        model.kind = .move
        _ = model.input.press(.digit(1))
        _ = model.input.press(.digit(0))
        _ = model.input.press(.digit(0))

        model.setReceivedManually(Decimal(125))
        #expect(model.receivedIsManual)
        #expect(model.receivedMajor == 125)

        model.setReceivedManually(nil)
        #expect(!model.receivedIsManual)

        let rates = RateTable(base: "GBP", rates: ["GBP": 1, "EUR": 1.2], updatedAt: .now)
        model.updateTransferQuote(from: "GBP", to: "EUR", rates: rates)
        #expect(model.receivedMajor == Decimal(120))
    }

    @Test("M12: Switching to a currency with different fraction digits preserves whole units")
    func matchCurrencyPreservesWholeUnits() {
        let model = AddPaymentModel(editing: nil, currencyCode: "GBP")
        model.input = AmountInput(money: Money(minorUnits: 2_500, currencyCode: "GBP"))
        model.matchCurrency("JPY")
        #expect(model.input.fractionDigits == 0)
        #expect(model.input.minorUnits == 25)

        model.matchCurrency("GBP")
        #expect(model.input.fractionDigits == 2)
        #expect(model.input.minorUnits == 2_500)
    }

    @Test("M14: MoneyStore.earliestPaymentDate caches earliest date and invalidates on mutation")
    func earliestPaymentDateCachesAndInvalidates() throws {
        let store = MoneyStore.sample()
        let first = try #require(store.earliestPaymentDate)
        #expect(first == store.payments.map(\.date).min())

        let older = try #require(store.calendar.date(byAdding: .year, value: -1, to: first))
        let cardID = try #require(store.cards.first?.id)
        let saved = store.save(Payment(amount: Money(minorUnits: 500, currencyCode: store.currencyCode), category: .groceries, cardID: cardID, note: "Old", date: older))
        #expect(saved)
        #expect(store.earliestPaymentDate == older)
    }

    @Test("M22: PeriodSummary.periodTitle includes the year for prior-year periods")
    func periodTitleIncludesYearForPriorYears() {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(secondsFromGMT: 0)!
        let now = cal.date(from: DateComponents(year: 2026, month: 6, day: 15))!
        let priorStart = cal.date(from: DateComponents(year: 2025, month: 11, day: 1))!
        let priorEnd = cal.date(from: DateComponents(year: 2025, month: 12, day: 1))!
        let title = PeriodSummary.periodTitle(
            interval: DateInterval(start: priorStart, end: priorEnd),
            offset: -7,
            calendar: cal,
            now: now,
            locale: Locale(identifier: "en_GB")
        )
        #expect(title.contains("2025"))

        let sameYearStart = cal.date(from: DateComponents(year: 2026, month: 4, day: 1))!
        let sameYearEnd = cal.date(from: DateComponents(year: 2026, month: 5, day: 1))!
        let sameTitle = PeriodSummary.periodTitle(
            interval: DateInterval(start: sameYearStart, end: sameYearEnd),
            offset: -2,
            calendar: cal,
            now: now,
            locale: Locale(identifier: "en_GB")
        )
        #expect(!sameTitle.contains("2026"))
    }
}
