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
                        "Payment USD 0", "Payment USD -12", "Payment XYZ 12", "USD 12",
                        "Payment USD 12.50 card 1234", "Payment USD 99999999999999999999999999"] {
            #expect(BankAlertParser.parse(message) == nil)
        }
    }

    @Test func boundedInputStress() {
        for _ in 0..<500 {
            #expect(BankAlertParser.parse(String(repeating: "Payment USD 12 ", count: 1000)) == nil)
            #expect(BankAlertParser.parse("Payment USD 12.50") != nil)
        }
    }
}
