import Foundation
import Testing
@testable import MoneyApp

/// Numbers follow the region. Formatters use non-breaking spaces, so compare
/// after normalising them.
struct MoneyFormattingTests {
    private func normalised(_ text: String) -> String {
        text.replacing("\u{00A0}", with: " ").replacing("\u{202F}", with: " ")
    }

    @Test("Region formats from the spec", arguments: [
        ("USD", "en_US", 1_292_601, "$12,926.01"),
        ("GBP", "en_GB", 1_292_601, "£12,926.01"),
        ("EUR", "de_DE", 1_292_601, "12.926,01 €"),
        ("INR", "en_IN", 123_456_700, "₹12,34,567.00"),
    ])
    func regionFormats(code: String, locale: String, minor: Int, expected: String) {
        let money = Money(minorUnits: minor, currencyCode: code)
        #expect(normalised(money.formatted(locale: Locale(identifier: locale))) == expected)
    }

    @Test("Styled balance preserves exact locale format and currency precision", arguments: [
        ("USD", "en_US", -129_601),
        ("EUR", "de_DE", 129_601),
        ("INR", "en_IN", 123_456_700),
        ("JPY", "ja_JP", 1_500),
        ("KWD", "ar_KW", 1_235),
        ("KZT", "kk_KZ", 129_601),
    ])
    func styledBalance(code: String, locale: String, minor: Int) {
        let money = Money(minorUnits: minor, currencyCode: code)
        let region = Locale(identifier: locale)
        let parts = money.balanceParts(locale: region)
        #expect(parts.map(\.text).joined() == money.formatted(locale: region))
        #expect(parts.contains { $0.subordinate })
        #expect(parts.contains { !$0.subordinate && $0.text.contains(where: \.isNumber) })
    }

    @Test("Decimal separator and fraction are subordinate, sign and grouping stay prominent")
    func styledBalanceFields() {
        let money = Money(minorUnits: -129_601, currencyCode: "USD")
        let parts = money.balanceParts(locale: Locale(identifier: "en_US"))
        #expect(parts.filter(\.subordinate).map(\.text).joined() == "$.01")
        #expect(parts.filter { !$0.subordinate }.map(\.text).joined() == "-1,296")
    }

    @Test("Minor units follow each currency's decimals")
    func minorUnits() {
        #expect(CurrencyInfo.fractionDigits(for: "JPY") == 0)
        #expect(CurrencyInfo.fractionDigits(for: "GBP") == 2)
        #expect(CurrencyInfo.fractionDigits(for: "KWD") == 3)
        #expect(Money(major: Decimal(string: "1.2345") ?? 0, currencyCode: "KWD").minorUnits == 1_235)
        #expect(Money(major: 1_500, currencyCode: "JPY").minorUnits == 1_500)
        #expect(Money(major: Decimal(string: "12.505") ?? 0, currencyCode: "GBP").minorUnits == 1_251)
    }

    @Test("Yen uses the glyph Medeo Sans has")
    func yenGlyph() {
        let text = Money(minorUnits: 1_500, currencyCode: "JPY").formatted(locale: Locale(identifier: "ja_JP"))
        #expect(!text.contains("\u{FFE5}"))
        #expect(text.contains("\u{00A5}"))
    }

    @Test("Big amounts shorten instead of cutting off")
    func compact() {
        let money = Money(minorUnits: 25_000_000, currencyCode: "GBP")
        // ICU writes "£250K" or "£250k" depending on the OS version; either is short.
        let text = normalised(money.compactFormatted(locale: Locale(identifier: "en_GB")))
        #expect(text.lowercased() == "£250k", "got \(text)")
    }
}
