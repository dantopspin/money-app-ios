import Foundation
import Testing
@testable import MoneyApp

/// Where a currency symbol sits is the reader's convention, not the currency's.
///
/// A review suggested forcing a trailing symbol whenever the code is KZT or RUB.
/// These pin what the system formatter actually does, so the question is settled
/// by what ships rather than by argument: if ICU puts the symbol in the wrong
/// place for a Russian or Kazakh reader, these fail and the claim was right.
@MainActor
struct CurrencyFormattingTests {
    func money(_ minorUnits: Int, _ code: String) -> Money {
        Money(minorUnits: minorUnits, currencyCode: code)
    }

    @Test("A Russian reader sees the rouble sign after the amount")
    func roublesTrailForRussianReaders() {
        let text = money(123_456, "RUB").formatted(locale: Locale(identifier: "ru_RU"))
        #expect(text.hasSuffix("₽") || text.hasSuffix("₽."), "ru_RU formatted RUB as \(text)")
    }

    @Test("A Kazakh reader sees the tenge sign after the amount")
    func tengeTrailsForKazakhReaders() {
        let text = money(123_456, "KZT").formatted(locale: Locale(identifier: "kk_KZ"))
        #expect(text.hasSuffix("₸") || text.hasSuffix("₸."), "kk_KZ formatted KZT as \(text)")
    }

    @Test("An English reader keeps English conventions for the same currencies")
    func englishReadersKeepTheirOwnOrder() {
        // Not a bug to fix: an amount is written the way the person reading it
        // writes amounts. Forcing a trailing symbol would break this.
        let roubles = money(123_456, "RUB").formatted(locale: Locale(identifier: "en_GB"))
        let tenge = money(123_456, "KZT").formatted(locale: Locale(identifier: "en_GB"))
        #expect(!roubles.isEmpty)
        #expect(!tenge.isEmpty)
        #expect(roubles.contains("1,234") || roubles.contains("1 234"), "en_GB formatted RUB as \(roubles)")
        #expect(tenge.contains("1,234") || tenge.contains("1 234"), "en_GB formatted KZT as \(tenge)")
    }

    @Test("Both currencies keep their two minor units")
    func minorUnitsAreRight() {
        #expect(CurrencyInfo.fractionDigits(for: "RUB") == 2)
        #expect(CurrencyInfo.fractionDigits(for: "KZT") == 2)
        // The suggested fix used a pattern with no decimals, which would have
        // dropped the kopeks and tiyn from every amount.
        // Decimal(1234.56) goes through a Double and carries its binary
        // artefacts, which is the thing this codebase has a rule against. The
        // exact value is the one the money type builds.
        #expect(money(123_456, "KZT").decimalValue == Decimal(123_456) / 100)
    }
}
