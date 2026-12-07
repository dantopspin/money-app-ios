import Foundation
import Testing
@testable import MoneyApp

struct ReceiptParserTests {
    @Test("Integer totals on explicit total lines")
    func integerTotals() {
        #expect(ReceiptParser.parse(lines: ["Shop", "Барлығы 4 500 ₸"], fractionDigits: 2).total == 450_000)
        #expect(ReceiptParser.parse(lines: ["Shop", "TOTAL 12000"], fractionDigits: 0).total == 12_000)
        #expect(ReceiptParser.parse(lines: ["Shop", "Receipt 123456"], fractionDigits: 2).total == nil)
    }

    @Test("Finds the shop and the TOTAL line, not the subtotal or VAT")
    func typicalReceipt() {
        let lines = [
            "COFFEE LAB",
            "12 High Street",
            "Latte x2   7.00",
            "Croissant  3.20",
            "Subtotal  10.20",
            "VAT 1.70",
            "TOTAL  10.20",
            "Card  10.20",
        ]
        let reading = ReceiptParser.parse(lines: lines, fractionDigits: 2)
        #expect(reading.merchant == "Coffee Lab")
        #expect(reading.total == 1_020)
        #expect(reading.isTotalConfident)
    }

    @Test("Oversized receipt amounts do not crash")
    func rejectsOverflow() {
        #expect(ReceiptParser.amounts(in: "TOTAL 9223372036854775807.99", fractionDigits: 2).isEmpty)
        #expect(ReceiptParser.amounts(in: "TOTAL 12.50", fractionDigits: -1).isEmpty)
    }

    @Test("Total including VAT counts")
    func inclVat() {
        let reading = ReceiptParser.parse(lines: ["Shop", "Total incl. VAT 12.50"], fractionDigits: 2)
        #expect(reading.total == 1_250)
    }

    @Test("Thousands and decimal comma: Итого 1 234,56")
    func russianReceipt() {
        let reading = ReceiptParser.parse(lines: ["МАГАЗИН", "Итого 1 234,56"], fractionDigits: 2)
        #expect(reading.total == 123_456)
        #expect(reading.isTotalConfident)
    }

    @Test("No total line: biggest amount, marked for checking")
    func fallback() {
        let reading = ReceiptParser.parse(lines: ["Market", "Apples 2.10", "Cheese 5.40"], fractionDigits: 2)
        #expect(reading.total == 540)
        #expect(!reading.isTotalConfident)
    }
    @Test func finalTotalBeatsTenderAndChange() {
        let result = ReceiptParser.parse(lines: ["SHOP", "TOTAL 12.50", "Cash tendered 20.00", "Change 7.50"], fractionDigits: 2)
        #expect(result.total == 1250)
        #expect(result.isTotalConfident)
    }

    @Test func splitLineAndChineseCurrency() {
        let result = ReceiptParser.parse(lines: ["星巴克咖啡", "实付", "人民币 100.00"], fractionDigits: 2)
        #expect(result.total == 10000)
        #expect(result.currencyCode == "CNY")
        #expect(result.merchant == "星巴克咖啡")
        #expect(ReceiptParser.suggestedCategory(merchant: "星巴克咖啡") == .eatingOut)
    }

    @Test func conflictingTotalsAreNotConfident() {
        let result = ReceiptParser.parse(lines: ["Shop", "TOTAL 10.00", "TOTAL 20.00"], fractionDigits: 2)
        #expect(result.total == nil)
        #expect(!result.isTotalConfident)
    }

    @Test func currencyAmbiguityIsNotGuessed() {
        let result = ReceiptParser.parse(lines: ["Shop", "TOTAL ¥100"], fractionDigits: 2)
        #expect(result.currencyCode == nil)
        #expect(result.currencyIsAmbiguous)
        #expect(!result.isTotalConfident)
        #expect(ReceiptParser.parse(lines: ["Shop", "TOTAL USD 100"], fractionDigits: 2).currencyCode == "USD")
    }

    @Test func explicitZeroDecimalCurrency() {
        let result = ReceiptParser.parse(lines: ["Shop", "TOTAL JPY 1200"], fractionDigits: 2)
        #expect(result.currencyCode == "JPY")
        #expect(result.total == 1200)
    }

    @Test func thousandsWithoutDecimals() {
        #expect(ReceiptParser.parse(lines: ["Shop", "TOTAL 1,234"], fractionDigits: 2).total == 123400)
    }

    @Test func validAndAmbiguousDates() throws {
        let calendar = Calendar(identifier: .gregorian)
        let now = try #require(calendar.date(from: DateComponents(year: 2026, month: 12, day: 7, hour: 12)))
        let iso = ReceiptParser.parse(lines: ["Shop", "2026-11-30", "TOTAL 10.00"], fractionDigits: 2, calendar: calendar, now: now)
        #expect(iso.date == calendar.date(from: DateComponents(year: 2026, month: 11, day: 30)))
        let ambiguous = ReceiptParser.parse(lines: ["Shop", "03/04/2026", "TOTAL 10.00"], fractionDigits: 2, calendar: calendar, now: now)
        #expect(ambiguous.date == nil)
        #expect(ambiguous.dateIsAmbiguous)
        let invalid = ReceiptParser.parse(lines: ["Shop", "2026-02-30", "TOTAL 10.00"], fractionDigits: 2, calendar: calendar, now: now)
        #expect(invalid.date == nil)
        #expect(invalid.dateIsAmbiguous)
    }

    @Test func unknownMerchantDoesNotDefaultToGroceries() {
        #expect(ReceiptParser.suggestedCategory(merchant: "Unknown") == .other)
    }
}
