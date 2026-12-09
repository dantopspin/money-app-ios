import Foundation

/// Deliberately conservative real-bank SMS parser.
/// - Supports $, £, €, ₸, ₽, тг/тенге, руб, and 3-letter ISO currency codes.
/// - Supports decimal separators (., ,), thousands separators (space, NBSP, narrow NBSP, comma, apostrophe),
///   masked card numbers, and explicitly labeled trailing balance/reference clauses.
/// - Rejects signed amounts, future obligations, promotional, pending, declined, refunded,
///   negated, OTP, incoming, balance-only, and ambiguous multi-amount messages.
/// - Never persists raw message text.
enum BankAlertParser {
    struct Capture: Equatable, Sendable {
        let amount: Money
        var merchant: String? = nil
        var cardLastFour: String? = nil
    }

    private static let currencyTokens: [String: String] = [
        "$": "USD",
        "£": "GBP",
        "€": "EUR",
        "₸": "KZT",
        "₽": "RUB",
        "тг": "KZT",
        "тенге": "KZT",
        "руб": "RUB",
    ]

    static func parse(_ input: String) -> Capture? {
        guard input.utf8.count <= 4096 else { return nil }
        // Normalize Unicode composition and non-breaking / narrow spaces to regular spaces.
        let text = input.precomposedStringWithCanonicalMapping
            .replacingOccurrences(of: "\u{00A0}", with: " ")
            .replacingOccurrences(of: "\u{202F}", with: " ")
            .replacingOccurrences(of: "\u{2009}", with: " ")
        let lower = text.lowercased()

        // Hard exclusions: OTP, declines, refunds, incoming, pending, promos, future obligations.
        let excluded = #"(?iu)\b(otp|verification|code|password|pin|declined|failed|rejected|cancelled|canceled|refund|refunded|reversal|reversed|received|credited|deposit|salary|pending|hold|pre-auth|authorization|blocked|promo|promotion|offer|discount|cashback|bonus|win|due|tomorrow|upcoming|scheduled|autopay|reminder|код|пароль|отказ|отклон\w*|отмен\w*|возврат\w*|поступлен\w*|зачислен\w*|пополнен\w*|в обработке|холд|акция|скидка|кэшбэк|бонус|завтра|предстоит|запланирован\w*|автоплат\w*|напоминан\w*|қайтар\w*|қабылданба\w*|құпиясөз|растау|түсім|күтуде|жеңілдік|ертең|жоспарлан\w*|алдағы)\b"#
        let futureObligation = #"(?iu)(will\s+be\s+(?:charged|debited|paid)|next\s+payment|к\s+оплате|будет\s+списан\w*|төлеу\s+керек)"#
        let negated = #"(?iu)\b(not\s+(?:paid|charged|debited|completed)|was\s+not|didn't|did\s+not|не\s+(?:оплачено|списано|прошла|прошел)|төленбеді)\b"#
        let outgoing = #"(?iu)\b(purchase|payment|paid|debited|spent|charged|оплата|покупка|списание|списано|төлем|сатып\s+алу|төленді|есептен\s+шығарылды)\b"#

        guard lower.range(of: excluded, options: .regularExpression) == nil,
              lower.range(of: futureObligation, options: .regularExpression) == nil,
              lower.range(of: negated, options: .regularExpression) == nil,
              lower.range(of: outgoing, options: .regularExpression) != nil else { return nil }

        var working = text

        // 1. Strip explicitly labeled trailing balance clauses (e.g. "Balance: $500.00", "Доступно: 120 000 ₸",
        //    "Остаток: 45 000 ₽", "Қалдық: 50 000 ₸") ONLY when separated by newline, comma, semicolon, or colon-labeled
        //    so account balances are never confused with payment amounts.
        let labeledBalancePattern = #"(?iu)(?:(?:^|[\n,;.|])[ \t]*(?:avail(?:able)?\.?\s+bal(?:ance)?|bal(?:ance)?|остаток|баланс|доступно|қалдық)[ \t]*:?[ \t]*(?:[A-Z]{3}|[$£€₸₽])?[ \t]*[0-9]+(?:[ ,'.][0-9]+)*(?:[ \t]*(?:[A-Z]{3}|[$£€₸₽]|тг\.?|тенге|руб\.?))?(?=$|[\n,;|]|\.[ \t]))"#
        if let balRegex = try? NSRegularExpression(pattern: labeledBalancePattern) {
            working = balRegex.stringByReplacingMatches(in: working, range: NSRange(working.startIndex..., in: working), withTemplate: " ")
        }
        // If an unlabeled/inline "balance"/"остаток"/"қалдық" keyword still remains, fail closed.
        let leftoverBalance = #"(?iu)\b(balance|available|limit|остаток|баланс|доступно|қалдық)\b"#
        guard working.lowercased().range(of: leftoverBalance, options: .regularExpression) == nil else { return nil }

        // 2. Strip explicitly labeled transaction reference / auth numbers (e.g. "Ref: 984721", "Txn ID #123456").
        let refPattern = #"(?iu)\b(?:ref(?:erence)?|txn(?:\s*id)?|auth(?:\s*id)?|rrn|id)[ \t]*[:#]?[ \t]*[A-Z0-9\-]{4,24}\b"#
        if let refRegex = try? NSRegularExpression(pattern: refPattern) {
            working = refRegex.stringByReplacingMatches(in: working, range: NSRange(working.startIndex..., in: working), withTemplate: " ")
        }

        // 3. Extract optional masked card last-4 (*1234, ••1234, XXXX1234, ending in 1234, карта *1234).
        var cardLastFour: String?
        let cardPattern = #"(?iu)(?:(?:\*{1,4}|•{1,4}|x{4})[ \t]*([0-9]{4})\b|\b(?:ending\s+(?:in\s+)?|карта\s+(?:\*{1,4}|•{1,4}))([0-9]{4})\b)"#
        if let cardRegex = try? NSRegularExpression(pattern: cardPattern) {
            let cardMatches = cardRegex.matches(in: working, range: NSRange(working.startIndex..., in: working))
            if cardMatches.count > 1 { return nil } // Multiple cards mentioned -> ambiguous
            if let match = cardMatches.first, let fullRange = Range(match.range, in: working) {
                if let r1 = Range(match.range(at: 1), in: working) {
                    cardLastFour = String(working[r1])
                } else if let r2 = Range(match.range(at: 2), in: working) {
                    cardLastFour = String(working[r2])
                }
                working.replaceSubrange(fullRange, with: " ")
            }
        }

        // 4. Strip standard dates and times so timestamps don't trigger extra-digit rejection.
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

        // 5. Match a single explicit currency + amount token.
        // Supports grouped thousands (1 250, 1,250.50, 1'250.50, 1.250,50) and decimal fractions,
        // while rejecting leading/trailing signs (+, -, −) adjacent to the amount or currency.
        let numCore = #"[0-9]{1,3}(?:[ ,'\.][0-9]{3})*(?:[.,][0-9]+)?|[0-9]+(?:[.,][0-9]+)?"#
        let curBefore = #"([A-Z]{3}|[$£€₸₽])"#
        let curAfter = #"([A-Z]{3}|[$£€₸₽]|тг\.?|тенге|руб\.?)"#
        let amountPattern = #"(?i)(?<![\p{L}\p{N}.,+\-−])(?:"# + curBefore + #"[ \t]*("# + numCore + #")|("# + numCore + #")[ \t]*"# + curAfter + #")(?![\p{L}\p{N}.,+\-−])"#

        guard let regex = try? NSRegularExpression(pattern: amountPattern) else { return nil }
        let matches = regex.matches(in: working, range: NSRange(working.startIndex..., in: working))
        guard matches.count == 1, let match = matches.first else { return nil }

        func group(_ index: Int) -> String? {
            guard let range = Range(match.range(at: index), in: working) else { return nil }
            return String(working[range])
        }

        guard let rawCurrency = group(1) ?? group(4),
              let rawNumber = group(2) ?? group(3) else { return nil }

        let normalizedCurKey = rawCurrency.trimmingCharacters(in: CharacterSet(charactersIn: ".")).lowercased()
        let code: String
        if let mapped = currencyTokens[normalizedCurKey] {
            code = mapped
        } else {
            // Require uppercase 3-letter ISO code for non-symbol tokens so random words never match.
            guard rawCurrency == rawCurrency.uppercased(), rawCurrency.count == 3,
                  Locale.commonISOCurrencyCodes.contains(rawCurrency) else { return nil }
            code = rawCurrency
        }

        guard let decimal = parseLocalizedAmount(rawNumber, currencyCode: code),
              let money = Money.checked(major: decimal, currencyCode: code),
              money.minorUnits > 0 else { return nil }

        // 6. Fail closed if any unexpected digits remain (e.g., second amount, unmasked card/account digits, OTP).
        guard let fullRange = Range(match.range, in: working) else { return nil }
        var remainder = working
        remainder.replaceSubrange(fullRange, with: " ")
        guard remainder.range(of: #"[0-9]"#, options: .regularExpression) == nil else { return nil }

        let merchant = extractMerchant(from: remainder)
        return Capture(amount: money, merchant: merchant, cardLastFour: cardLastFour)
    }

    /// Parses grouped and decimal amounts unambiguously:
    /// - "1 250,50" -> 1250.50
    /// - "1,250.50" -> 1250.50
    /// - "1.250,50" -> 1250.50
    /// - "1,000" -> 1000 (thousands separator when 3 digits follow and fractionDigits == 2)
    /// - Rejects invalid 3-digit decimals like "12.345" when currency has 2 fraction digits!
    private static func parseLocalizedAmount(_ raw: String, currencyCode: String) -> Decimal? {
        let fractionDigits = CurrencyInfo.fractionDigits(for: currencyCode)
        // Strip spaces and apostrophe thousands separators first.
        let compact = raw.replacingOccurrences(of: " ", with: "").replacingOccurrences(of: "'", with: "")
        let hasDot = compact.contains(".")
        let hasComma = compact.contains(",")

        let normalized: String
        if hasDot && hasComma {
            // Whichever appears last is the decimal separator.
            if let lastDot = compact.lastIndex(of: "."), let lastComma = compact.lastIndex(of: ",") {
                if lastDot > lastComma {
                    let parts = compact.split(separator: ".")
                    guard parts.count == 2, parts[1].count <= fractionDigits else { return nil }
                    normalized = parts[0].replacingOccurrences(of: ",", with: "") + "." + parts[1]
                } else {
                    let parts = compact.split(separator: ",")
                    guard parts.count == 2, parts[1].count <= fractionDigits else { return nil }
                    normalized = parts[0].replacingOccurrences(of: ".", with: "") + "." + parts[1]
                }
            } else {
                return nil
            }
        } else if hasComma {
            let parts = compact.split(separator: ",", omittingEmptySubsequences: false)
            if parts.count > 2 {
                // Multiple commas -> thousands grouping (e.g. "1,250,000"), every trailing group must be 3 digits.
                guard parts.dropFirst().allSatisfy({ $0.count == 3 }) else { return nil }
                normalized = parts.joined()
            } else if parts.count == 2 {
                if parts[1].count == 3 && parts[0].count >= 1 && parts[0].count <= 3 {
                    // Unambiguous thousands grouping like "1,000" or "25,000"
                    normalized = String(parts[0]) + String(parts[1])
                } else if parts[1].count >= 1 && parts[1].count <= fractionDigits {
                    normalized = String(parts[0]) + "." + String(parts[1])
                } else {
                    return nil
                }
            } else {
                return nil
            }
        } else if hasDot {
            let parts = compact.split(separator: ".", omittingEmptySubsequences: false)
            if parts.count > 2 {
                // Multiple dots -> European thousands grouping (e.g. "1.250.000").
                guard parts.dropFirst().allSatisfy({ $0.count == 3 }) else { return nil }
                normalized = parts.joined()
            } else if parts.count == 2 {
                // Single dot: must be valid decimal fraction (reject "12.345" for 2-digit currencies!).
                guard parts[1].count >= 1 && parts[1].count <= fractionDigits else { return nil }
                normalized = compact
            } else {
                return nil
            }
        } else {
            normalized = compact
        }

        return Decimal(string: normalized, locale: Locale(identifier: "en_US_POSIX"))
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
