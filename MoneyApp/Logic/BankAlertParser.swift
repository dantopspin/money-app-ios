import Foundation

/// Deliberately conservative. No balance, OTP, refund or declined-payment inference.
/// Only a single explicit ISO-currency amount in an outgoing-payment message.
enum BankAlertParser {
    struct Capture: Equatable, Sendable {
        let amount: Money
    }

    static func parse(_ input: String) -> Capture? {
        guard input.utf8.count <= 4096 else { return nil }
        let text = input.precomposedStringWithCanonicalMapping
        let lower = text.lowercased()
        let excluded = #"(?iu)\b(otp|verification|code|password|declined|failed|refund|refunded|reversal|reversed|received|credited|balance|код|пароль|отказ|отклон\w*|возврат\w*|поступлен\w*|зачислен\w*|баланс|остаток|қалдық|қайтар\w*|қабылданба\w*|құпиясөз|растау|түсім)\b"#
        let outgoing = #"(?iu)\b(purchase|payment|paid|debited|spent|оплата|покупка|списание|списано|төлем|сатып алу|төленді|есептен шығарылды)\b"#
        guard lower.range(of: excluded, options: .regularExpression) == nil,
              lower.range(of: outgoing, options: .regularExpression) != nil else { return nil }
        // Accept plain ungrouped numbers, with a decimal point or comma only.
        // Reject ambiguous three-digit decimal/grouping separators below.
        let pattern = #"(?<![\p{L}\p{N}.,])(?:([A-Z]{3})[ \t]+([0-9]+(?:[.,][0-9]+)?)|([0-9]+(?:[.,][0-9]+)?)[ \t]*([A-Z]{3}))(?![\p{L}\p{N}.,])"#
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return nil }
        let matches = regex.matches(in: text, range: NSRange(text.startIndex..., in: text))
        guard matches.count == 1, let match = matches.first else { return nil }
        func group(_ index: Int) -> String? {
            guard let range = Range(match.range(at: index), in: text) else { return nil }
            return String(text[range])
        }
        guard let code = group(1) ?? group(4), Locale.commonISOCurrencyCodes.contains(code),
              let number = group(2) ?? group(3) else { return nil }
        let pieces = number.split(whereSeparator: { $0 == "." || $0 == "," })
        guard pieces.count <= 2,
              pieces.count == 1 || (pieces[1].count <= CurrencyInfo.fractionDigits(for: code) && pieces[1].count != 3),
              let decimal = Decimal(string: number.replacingOccurrences(of: ",", with: "."), locale: Locale(identifier: "en_US_POSIX")),
              let money = Money.checked(major: decimal, currencyCode: code),
              money.minorUnits > 0 else { return nil }
        // A separate numeric token may be a grouped amount, another amount,
        // account number or verification code. Fail closed rather than guessing.
        guard let fullRange = Range(match.range, in: text) else { return nil }
        var remainder = text
        remainder.replaceSubrange(fullRange, with: " ")
        guard remainder.range(of: #"[0-9]"#, options: .regularExpression) == nil else { return nil }
        return Capture(amount: money)
    }
}
