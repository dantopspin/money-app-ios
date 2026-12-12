import Foundation
import Testing
@testable import MoneyApp

struct BankAlertParserTests {
    @Test func explicitOutgoingAmounts() {
        #expect(BankAlertParser.parse("Purchase USD 12.50")?.amount == Money(minorUnits: 1250, currencyCode: "USD"))
        #expect(BankAlertParser.parse("Покупка 1500 KZT")?.amount == Money(minorUnits: 150000, currencyCode: "KZT"))
        #expect(BankAlertParser.parse("Төлем 15,50 EUR")?.amount == Money(minorUnits: 1550, currencyCode: "EUR"))
    }

    @Test func regionalAndInternationalRealBankSMSFormats() {
        // US Chase / Apple Card style with $, comma thousands, masked card, merchant, and trailing balance
        let chase = BankAlertParser.parse("Chase: You made a $1,250.50 purchase at WHOLE FOODS with card ending in 4321. Balance: $4,100.00")
        #expect(chase?.amount == Money(minorUnits: 125_050, currencyCode: "USD"))
        #expect(chase?.cardLastFour == "4321")
        #expect(chase?.merchant == "WHOLE FOODS with card")

        // Kaspi / Halyk (KZ) style with NBSP thousands separator, ₸, masked card, and trailing balance line
        let kaspi = BankAlertParser.parse("Покупка: 4\u{00A0}500 ₸ в MAGNUM *1234\nДоступно: 120\u{00A0}000 ₸")
        #expect(kaspi?.amount == Money(minorUnits: 450_000, currencyCode: "KZT"))
        #expect(kaspi?.cardLastFour == "1234")
        #expect(kaspi?.merchant == "MAGNUM")

        // Kazakh Halyk style with тг and Қалдық trailing line
        let halyk = BankAlertParser.parse("Сатып алу 2 500,50 тг *9876\nҚалдық: 50 000 тг")
        #expect(halyk?.amount == Money(minorUnits: 250_050, currencyCode: "KZT"))
        #expect(halyk?.cardLastFour == "9876")

        // Russian Tinkoff / Sber style with ₽, NBSP, Ref number, and Остаток
        let tinkoff = BankAlertParser.parse("Покупка 1\u{202F}250,00 ₽ в Пятерочка. Карта *5678. Ref: 984721. Остаток: 45 000 ₽")
        #expect(tinkoff?.amount == Money(minorUnits: 125_000, currencyCode: "RUB"))
        #expect(tinkoff?.cardLastFour == "5678")

        // European decimal/thousands format (1.250,75 €)
        let eu = BankAlertParser.parse("Payment 1.250,75 € at Zara ••7788 09.12.2026 14:32")
        #expect(eu?.amount == Money(minorUnits: 125_075, currencyCode: "EUR"))
        #expect(eu?.cardLastFour == "7788")
        #expect(eu?.merchant == "Zara")

        // UK Monzo / Revolut with £ and Txn ID
        let uk = BankAlertParser.parse("Paid £14.50 at Coffee House *4321 Txn ID: 882199 09/12/2026 09:15")
        #expect(uk?.amount == Money(minorUnits: 1450, currencyCode: "GBP"))
        #expect(uk?.cardLastFour == "4321")
        #expect(uk?.merchant == "Coffee House")
    }

    @Test func unsafeMessagesRejected() {
        for message in ["Balance: USD 300",
                        "Payment USD 12.50 balance USD 300",
                        "Payment USD 12.50 declined",
                        "Payment USD 12.50 refund",
                        "Payment USD 12.50 OTP 1234",
                        "Payment USD 12.345",
                        "Payment USD 0",
                        "Payment USD -12",
                        "Payment -12 USD",
                        "Payment +12 USD",
                        "Payment 12 USD-",
                        "Payment 12 USD+",
                        "Payment −12 USD",
                        "Payment XYZ 12",
                        "USD 12",
                        "Payment USD 12.50 card 1234",
                        "Payment USD 99999999999999999999999999",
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
                        "Төлем 1500 KZT төлеу керек",
                        "Purchase $12.50 and $25.00"] {
            #expect(BankAlertParser.parse(message) == nil, "Expected nil for: \(message)")
        }
    }

    @Test @MainActor func ambiguousMultiAccountRequiresSelectionAndDeduplicates() {
        let c1 = Card(name: "Main", currencyCode: "GBP", tint: .violet, lastFour: "1111", openingBalance: 50_000)
        let c2 = Card(name: "Second", currencyCode: "GBP", tint: .ink, lastFour: "2222", openingBalance: 30_000)
        let plan = SpendingPlan(limit: Money(minorUnits: 80_000, currencyCode: "GBP"), start: .now, end: .now.addingTimeInterval(86_400 * 14))
        let store = MoneyStore(snapshot: MoneySnapshot(cards: [c1, c2], payments: [], bills: [], plan: plan, checkItems: []))
        let amount = Money(minorUnits: 1250, currencyCode: "GBP")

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
        #expect(store.catchPayment(amount: secondAmount, merchant: "Shop", source: .bankAlert, cardLastFour: "1111"))
        #expect(store.checkItems.count == 3)
        #expect(store.checkItems.last?.suggestedCardID == c1.id)
        #expect(store.catchPayment(amount: secondAmount, merchant: "Shop", source: .bankAlert, cardLastFour: "1111"))
        #expect(store.checkItems.count == 3)
    }

    @Test func boundedInputStress() {
        for _ in 0..<500 {
            #expect(BankAlertParser.parse(String(repeating: "Payment USD 12 ", count: 1000)) == nil)
            #expect(BankAlertParser.parse("Payment USD 12.50") != nil)
        }
    }
}
