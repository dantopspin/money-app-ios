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
}
