import Foundation

/// Deliberately conservative. Rejects promotional, pending, declined, refunded,
/// negated, OTP, balance, incoming, and ambiguous messages.
/// Extracts only a single explicit outgoing payment amount, optional masked card
/// suffix, and optional short merchant label — never persists raw message text.
enum BankAlertParser {
    struct Capture: Equatable, Sendable {
        let amount: Money
        var merchant: String? = nil
        var cardLastFour: String? = nil
    }

    private static let symbolCurrencies: [String: String] = [
        "£": "GBP",
        "€": "EUR",
        "₸": "KZT",
        "₽": "RUB",
    ]

    static func parse(_ input: String) -> Capture? {
        guard input.utf8.count <= 4096 else { return nil }
        let text = input.precomposedStringWithCanonicalMapping
        let lower = text.lowercased()

        let excluded = #"(?iu)\b(otp|verification|code|password|pin|declined|failed|rejected|cancelled|canceled|refund|refunded|reversal|reversed|received|credited|deposit|salary|balance|available|limit|pending|hold|pre-auth|authorization|blocked|promo|promotion|offer|discount|cashback|bonus|win|due|tomorrow|upcoming|scheduled|autopay|reminder|код|пароль|отказ|отклон\w*|отмен\w*|возврат\w*|поступлен\w*|зачислен\w*|пополнен\w*|баланс|остаток|доступно|в обработке|холд|акция|скидка|кэшбэк|бонус|завтра|предстоит|запланирован\w*|автоплат\w*|напоминан\w*|қалдық|қайтар\w*|қабылданба\w*|құпиясөз|растау|түсім|күтуде|жеңілдік|ертең|жоспарлан\w*|алдағы)\b"#
        let futureObligation = #"(?iu)(will\s+be\s+(?:charged|debited|paid)|next\s+payment|к\s+оплате|будет\s+списан\w*|төлеу\s+керек)"#
        let negated = #"(?iu)\b(not\s+(?:paid|charged|debited|completed)|was\s+not|didn't|did\s+not|не\s+(?:оплачено|списано|прошла|прошел)|төленбеді)\b"#
        let outgoing = #"(?iu)\b(purchase|payment|paid|debited|spent|charged|оплата|покупка|списание|списано|төлем|сатып алу|төленді|есептен шығарылды)\b"#

        guard lower.range(of: excluded, options: .regularExpression) == nil,
              lower.range(of: futureObligation, options: .regularExpression) == nil,
              lower.range(of: negated, options: .regularExpression) == nil,
              lower.range(of: outgoing, options: .regularExpression) != nil else { return nil }

        // Extract optional masked card last-4 (e.g. *1234, ••1234, •••• 1234)
        var working = text
        var cardLastFour: String?
        let cardPattern = #"(?:\*{1,4}|•{1,4})\s*([0-9]{4})\b"#
        if let cardRegex = try? NSRegularExpression(pattern: cardPattern) {
            let cardMatches = cardRegex.matches(in: working, range: NSRange(working.startIndex..., in: working))
            if cardMatches.count > 1 { return nil } // Multiple cards mentioned -> ambiguous
            if let match = cardMatches.first, let fullRange = Range(match.range, in: working),
               let r1 = Range(match.range(at: 1), in: working) {
                cardLastFour = String(working[r1])
                working.replaceSubrange(fullRange, with: " ")
            }
        }

        // Strip standard dates and times so legitimate timestamps don't trigger extra-digit rejection.
        let dateTimePatterns = [
            #"\b[0-9]{4}-[0-9]{2}-[0-9]{2}\b"#,
            #"\b[0-9]{1,2}[./][0-9]{1,2}[./][0-9]{2,4}\b"#,
            #"\b[0-2]?[0-9]:[0-5][0-9](?::[0-5][0-9])?\b"#,
        ]
        for dtPattern in dateTimePatterns {
            if let regex = try? NSRegularExpression(pattern: dtPattern) {
                working = regex.stringByReplacingMatches(in: working, range: NSRange(working.startIndex..., in: working), withTemplate: " ")
            }
        }

        // Match either an explicit 3-letter ISO currency code or an unambiguous currency symbol (£, €, ₸, ₽).
        // Reject leading/trailing signs (+, -, −) adjacent to the amount or currency token.
        let amountPattern = #"(?<![\p{L}\p{N}.,+\-−])(?:([A-Z]{3}|[£€₸₽])[ \t]*([0-9]+(?:[.,][0-9]+)?)|([0-9]+(?:[.,][0-9]+)?)[ \t]*([A-Z]{3}|[£€₸₽]))(?![\p{L}\p{N}.,+\-−])"#
        guard let regex = try? NSRegularExpression(pattern: amountPattern) else { return nil }
        let matches = regex.matches(in: working, range: NSRange(working.startIndex..., in: working))
        guard matches.count == 1, let match = matches.first else { return nil }

        func group(_ index: Int) -> String? {
            guard let range = Range(match.range(at: index), in: working) else { return nil }
            return String(working[range])
        }

        guard let rawCurrency = group(1) ?? group(4),
              let number = group(2) ?? group(3) else { return nil }
        let code = symbolCurrencies[rawCurrency] ?? rawCurrency
        guard Locale.commonISOCurrencyCodes.contains(code) else { return nil }

        let pieces = number.split(whereSeparator: { $0 == "." || $0 == "," })
        guard pieces.count <= 2,
              pieces.count == 1 || (pieces[1].count <= CurrencyInfo.fractionDigits(for: code) && pieces[1].count != 3),
              let decimal = Decimal(string: number.replacingOccurrences(of: ",", with: "."), locale: Locale(identifier: "en_US_POSIX")),
              let money = Money.checked(major: decimal, currencyCode: code),
              money.minorUnits > 0 else { return nil }

        // A separate numeric token may be a grouped amount, another amount, balance,
        // account number or verification code. Fail closed rather than guessing.
        guard let fullRange = Range(match.range, in: working) else { return nil }
        var remainder = working
        remainder.replaceSubrange(fullRange, with: " ")
        guard remainder.range(of: #"[0-9]"#, options: .regularExpression) == nil else { return nil }

        let merchant = extractMerchant(from: remainder)
        return Capture(amount: money, merchant: merchant, cardLastFour: cardLastFour)
    }

    private static func extractMerchant(from remainder: String) -> String? {
        let pattern = #"(?iu)(?:\b(?:at|to|merchant:?|в)\s+)([\p{L}][\p{L}\s&'.\-]{1,40})"#
        guard let regex = try? NSRegularExpression(pattern: pattern),
              let match = regex.firstMatch(in: remainder, range: NSRange(remainder.startIndex..., in: remainder)),
              let range = Range(match.range(at: 1), in: remainder) else { return nil }
        let cleaned = remainder[range]
            .components(separatedBy: .newlines).first?
            .trimmingCharacters(in: CharacterSet.whitespacesAndNewlines.union(.punctuationCharacters)) ?? ""
        guard !cleaned.isEmpty else { return nil }
        return String(cleaned.prefix(TextLimit.name))
    }
}
