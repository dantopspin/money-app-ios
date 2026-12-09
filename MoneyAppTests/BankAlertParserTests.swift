import Foundation
import Testing
@testable import MoneyApp

struct BankAlertParserTests {
    @Test func explicitOutgoingAmounts() {
        #expect(BankAlertParser.parse("Purchase USD 12.50")?.amount == Money(minorUnits: 1250, currencyCode: "USD"))
        #expect(BankAlertParser.parse("Покупка 1500 KZT")?.amount == Money(minorUnits: 150000, currencyCode: "KZT"))
        #expect(BankAlertParser.parse("Төлем 15,50 EUR")?.amount == Money(minorUnits: 1550, currencyCode: "EUR"))
    }

    @Test func unsafeMessagesRejected() {
        for message in ["Payment USD 12.50 balance USD 300", "Payment USD 12.50 declined",
                        "Payment USD 12.50 refund", "Payment USD 12.50 OTP 1234",
                        "Payment USD 1,000", "Payment 1 000 USD", "Payment USD 12.345",
                        "Payment USD 0", "Payment USD -12", "Payment -12 USD", "Payment +12 USD",
                        "Payment 12 USD-", "Payment 12 USD+", "Payment −12 USD",
                        "Payment XYZ 12", "USD 12",
                        "Payment USD 12.50 card 1234", "Payment USD 99999999999999999999999999",
                        "Promo: 10% cashback on Payment USD 12.50",
                        "Pending authorization USD 12.50 purchase",
                        "Payment USD 12.50 was not paid",
                        "Payment USD 12.50 due tomorrow",
                        "Upcoming payment USD 12.50 scheduled",
                        "Покупка 1500 KZT в обработке",
                        "Оплата 500 RUB не списано",
                        "Оплата 1500 KZT завтра",
                        "Списание 500 RUB будет списано",
                        "Төлем 1500 KZT ертең",
                        "Төлем 1500 KZT төлеу керек"] {
            #expect(BankAlertParser.parse(message) == nil, "Expected nil for: \(message)")
        }
    }

    @Test func maskedCardTimestampAndMerchantExtracted() {
        let capture = BankAlertParser.parse("Purchase £14.50 at Coffee House *4321 09.12.2026 14:32")
        #expect(capture?.amount == Money(minorUnits: 1450, currencyCode: "GBP"))
        #expect(capture?.cardLastFour == "4321")
        #expect(capture?.merchant == "Coffee House")
    }

    @Test @MainActor func ambiguousMultiAccountRequiresSelectionAndDeduplicates() {
        let c1 = Card(name: "Main", currencyCode: "GBP", tint: .violet, lastFour: "1111", openingBalance: 50_000)
        let c2 = Card(name: "Second", currencyCode: "GBP", tint: .ink, lastFour: "2222", openingBalance: 30_000)
        let plan = SpendingPlan(limit: Money(minorUnits: 80_000, currencyCode: "GBP"), start: .now, end: .now.addingTimeInterval(86_400 * 14))
        let store = MoneyStore(snapshot: MoneySnapshot(cards: [c1, c2], payments: [], bills: [], plan: plan, checkItems: []))
        let amount = Money(minorUnits: 1250, currencyCode: "GBP")

        // Without lastFour across 2 GBP accounts -> requires explicit card selection
        #expect(store.catchPayment(amount: amount, merchant: "Cafe", source: .bankAlert, cardLastFour: nil))
        #expect(store.checkItems.count == 1)
        #expect(store.checkItems[0].needsCardSelection == true)

        // Rapid duplicate within 120s is deduplicated
        #expect(store.catchPayment(amount: amount, merchant: "Cafe", source: .bankAlert, cardLastFour: nil))
        #expect(store.checkItems.count == 1)

        // With unique lastFour -> selects exact card without ambiguity
        let secondAmount = Money(minorUnits: 2500, currencyCode: "GBP")
        #expect(store.catchPayment(amount: secondAmount, merchant: "Shop", source: .bankAlert, cardLastFour: "2222"))
        #expect(store.checkItems.count == 2)
        #expect(store.checkItems[1].suggestedCardID == c2.id)
        #expect(store.checkItems[1].needsCardSelection == nil)
    }

    @Test func boundedInputStress() {
        for _ in 0..<500 {
            #expect(BankAlertParser.parse(String(repeating: "Payment USD 12 ", count: 1000)) == nil)
            #expect(BankAlertParser.parse("Payment USD 12.50") != nil)
        }
    }
}
