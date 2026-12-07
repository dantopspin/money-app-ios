import Foundation

/// The receipt is only a suggestion; never a saved transaction.
struct ReceiptReading: Equatable, Sendable {
    var merchant: String?
    /// Minor units in the detected currency, or the supplied card currency when unknown.
    var total: Int?
    var isTotalConfident: Bool
    var currencyCode: String? = nil
    var currencyIsAmbiguous = false
    var date: Date? = nil
    var dateIsAmbiguous = false
}

enum ReceiptParser {
    static func parse(lines: [String], fractionDigits: Int, calendar: Calendar = .current, now: Date = .now) -> ReceiptReading {
        let cleaned = lines.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
        let currency = detectCurrency(cleaned)
        let digits = currency.code.map { CurrencyInfo.fractionDigits(for: $0) } ?? fractionDigits
        var candidates: [(value: Int, rank: Int)] = []
        for (index, line) in cleaned.enumerated() {
            let rank = totalRank(line.lowercased())
            guard rank > 0 else { continue }
            let values = explicitAmounts(in: line, fractionDigits: digits)
            if values.count == 1, let value = values.first {
                candidates.append((value, rank))
            } else if values.isEmpty, cleaned.indices.contains(index + 1),
                      let value = standaloneAmount(cleaned[index + 1], fractionDigits: digits) {
                candidates.append((value, rank))
            } else if values.count > 1 {
                // Multiple amounts on a total line are never a confident result.
                candidates.append(contentsOf: values.map { ($0, rank) })
            }
        }
        let bestRank = candidates.map(\.rank).max() ?? 0
        let best = Set(candidates.filter { $0.rank == bestRank }.map(\.value))
        let total = best.count == 1 ? best.first : best.isEmpty
            ? cleaned.filter { !excluded($0.lowercased()) }.flatMap { amounts(in: $0, fractionDigits: digits) }.max()
            : nil
        let date = detectDate(cleaned, calendar: calendar, now: now)
        return ReceiptReading(merchant: merchant(in: cleaned), total: total,
                              isTotalConfident: best.count == 1 && !currency.ambiguous,
                              currencyCode: currency.code, currencyIsAmbiguous: currency.ambiguous,
                              date: date.value, dateIsAmbiguous: date.ambiguous)
    }

    /// Parse whole and fractional values without floating point or silently truncating precision.
    private static func minorUnits(_ raw: String, fractionDigits: Int) -> Int? {
        guard (0...9).contains(fractionDigits) else { return nil }
        let compact = raw.filter { !$0.isWhitespace }
        guard !compact.isEmpty, let minor = CSVImporter.parseAmount(compact, fractionDigits: fractionDigits), minor > 0 else { return nil }
        // Three trailing digits are grouping for ordinary two-decimal currencies.
        // Reject non-zero fractions beyond the selected currency's precision.
        if let separator = compact.lastIndex(where: { $0 == "." || $0 == "," }) {
            let tail = compact[compact.index(after: separator)...]
            let separators = compact.filter { $0 == "." || $0 == "," }
            let grouping = tail.count == 3 && fractionDigits != 3 && Set(separators).count == 1
            if !grouping && tail.count > fractionDigits && tail.dropFirst(fractionDigits).contains(where: { $0 != "0" }) { return nil }
        }
        return minor
    }

    /// A complete numeric token, never a substring of a reference or another amount.
    private static var numberPattern: Regex<Substring> { #/(?:\d{1,3}(?:[ ,.\u{00A0}\u{202F}]\d{3})+|\d+)(?:[.,]\d{1,3})?(?![\d.,])/# }

    private static func hasNumericBoundary(_ line: String, _ start: String.Index) -> Bool {
        guard start != line.startIndex else { return true }
        let previous = line[line.index(before: start)]
        return !previous.isNumber && !".,-−".contains(previous)
    }

    static func amounts(in line: String, fractionDigits: Int) -> [Int] {
        line.matches(of: numberPattern).filter { hasNumericBoundary(line, $0.range.lowerBound) }.compactMap { match in
            let raw = String(match.output)
            guard raw.contains(".") || raw.contains(",") else { return nil }
            return minorUnits(raw, fractionDigits: fractionDigits)
        }
    }

    private static func explicitAmounts(in line: String, fractionDigits: Int) -> [Int] {
        guard !line.contains("%"), !line.contains("/") else { return [] }
        return line.matches(of: numberPattern).filter { hasNumericBoundary(line, $0.range.lowerBound) }.compactMap { minorUnits(String($0.output), fractionDigits: fractionDigits) }
    }

    private static func standaloneAmount(_ line: String, fractionDigits: Int) -> Int? {
        let stripped = stripCurrency(line).trimmingCharacters(in: .whitespacesAndNewlines)
        guard let match = stripped.wholeMatch(of: numberPattern) else { return nil }
        return minorUnits(String(match.output), fractionDigits: fractionDigits)
    }

    private static let codes = ["USD", "EUR", "GBP", "KZT", "RUB", "CNY", "JPY", "KRW", "INR", "CAD", "AUD", "CHF", "UZS", "AED", "HKD", "SGD", "NZD", "TRY", "THB", "PLN", "KWD", "BHD", "OMR", "SAR", "QAR", "TWD", "MXN", "BRL"]
    private static let symbols: [(String, String)] = [("₸", "KZT"), ("₽", "RUB"), ("€", "EUR"), ("£", "GBP"), ("₹", "INR"), ("₩", "KRW"), ("人民币", "CNY"), ("元", "CNY"), ("円", "JPY")]
    private static func detectCurrency(_ lines: [String]) -> (code: String?, ambiguous: Bool) {
        // Only monetary lines or explicit currency labels; merchant names aren't currency evidence.
        let evidence = lines.filter { line in
            !line.matches(of: numberPattern).isEmpty || line.lowercased().contains("currency")
        }.joined(separator: " ")
        let upper = evidence.uppercased()
        let tokens = Set(upper.split(whereSeparator: { !$0.isLetter }).map(String.init))
        var found = Set(codes.filter { tokens.contains($0) })
        for (symbol, code) in symbols where evidence.contains(symbol) { found.insert(code) }
        let dollarCodes: Set<String> = ["USD", "CAD", "AUD", "HKD", "SGD", "NZD", "TWD", "MXN"]
        let yenCodes: Set<String> = ["JPY", "CNY"]
        let unresolvedSymbol = (evidence.contains("$") && found.isDisjoint(with: dollarCodes))
            || ((evidence.contains("¥") || evidence.contains("￥")) && found.isDisjoint(with: yenCodes))
        return (found.count == 1 && !unresolvedSymbol ? found.first : nil, found.count > 1 || unresolvedSymbol)
    }

    private static func stripCurrency(_ line: String) -> String {
        var result = line.uppercased()
        for code in codes { result = result.replacingOccurrences(of: code, with: "") }
        for (symbol, _) in symbols { result = result.replacingOccurrences(of: symbol, with: "") }
        for symbol in ["$", "¥", "￥"] { result = result.replacingOccurrences(of: symbol, with: "") }
        return result
    }

    private static func detectDate(_ lines: [String], calendar: Calendar, now: Date) -> (value: Date?, ambiguous: Bool) {
        let iso = #/(\d{4})[-./年](\d{1,2})[-./月](\d{1,2})(?:日)?(?!\d)/#
        let local = #/(\d{1,2})[-./](\d{1,2})[-./](\d{4})(?!\d)/#
        var dates = Set<Date>()
        var ambiguous = false
        func add(_ y: Int?, _ m: Int?, _ d: Int?) {
            guard let y, let m, let d, (1900...2100).contains(y),
                  let value = calendar.date(from: DateComponents(year: y, month: m, day: d)),
                  calendar.component(.year, from: value) == y,
                  calendar.component(.month, from: value) == m,
                  calendar.component(.day, from: value) == d,
                  value <= now else { ambiguous = true; return }
            dates.insert(value)
        }
        for line in lines {
            for match in line.matches(of: iso) where hasNumericBoundary(line, match.range.lowerBound) { add(Int(match.output.1), Int(match.output.2), Int(match.output.3)) }
            for match in line.matches(of: local) where hasNumericBoundary(line, match.range.lowerBound) {
                guard let a = Int(match.output.1), let b = Int(match.output.2) else { continue }
                if a <= 12 && b <= 12 && a != b { ambiguous = true; continue }
                if a > 12 { add(Int(match.output.3), b, a) }
                else { add(Int(match.output.3), a, b) }
            }
        }
        return (dates.count == 1 && !ambiguous ? dates.first : nil, ambiguous || dates.count > 1)
    }

    static func merchant(in lines: [String]) -> String? {
        lines.prefix(6).first { line in
            let letters = line.filter(\.isLetter).count
            let digits = line.filter(\.isNumber).count
            let lower = line.lowercased()
            return letters >= 2 && digits <= letters / 2 && totalRank(lower) == 0 && !excluded(lower)
                && !skippedHeadings.contains(where: { lower.contains($0) })
        }
        .map { line in
            guard line == line.uppercased() else { return line }
            return line.split(separator: " ").map { $0.prefix(1).uppercased() + $0.dropFirst().lowercased() }.joined(separator: " ")
        }
    }

    static func suggestedCategory(merchant: String) -> SpendCategory {
        let lower = merchant.lowercased()
        let rules: [(SpendCategory, [String])] = [
            (.eatingOut, ["咖啡", "餐厅", "餐饮", "кофей", "мейрамхана", "дәмхана"]),
            (.groceries, ["超市", "便利店", "магнум", "magnum", "азық-түлік"]),
            (.transport, ["滴滴", "地铁", "加油", "жанармай"]),
            (.health, ["药店", "药房", "дәріхана"])
        ]
        return rules.first(where: { rule in rule.1.contains(where: { lower.contains($0) }) })?.0
            ?? SpokenPaymentParser.guessCategory(for: lower)
    }

    private static func totalRank(_ lower: String) -> Int {
        guard !excluded(lower) else { return 0 }
        if finalWords.contains(where: { lower.contains($0) }) { return 3 }
        if totalWords.contains(where: { lower.contains($0) }) { return 2 }
        return 0
    }

    private static let finalWords = ["grand total", "amount due", "total due", "balance due", "to pay", "amount paid", "к оплате", "оплачено", "төлеуге", "实付", "应付", "合计", "总计"]
    private static let totalWords = ["total", "итого", "сумма", "barlyǵy", "барлығы", "jami", "gesamt", "summe", "totale", "合計", "小计合计"]
    private static let excludedTotalWords = ["subtotal", "sub total", "sub-total", "change", "cash tender", "cash received", "cash paid", "tendered", "сдача", "наличными", "items", "ндс", "找零", "小计", "收款", "现金", "discount", "скидка", "折扣", "refund", "возврат", "退款"]
    private static func excluded(_ lower: String) -> Bool {
        excludedTotalWords.contains(where: { lower.contains($0) })
            || ((lower.contains("vat") || lower.contains("tax")) && !lower.contains("incl"))
    }
    private static let skippedHeadings = ["receipt", "tax invoice", "invoice", "welcome", "чек", "кассовый", "thank", "tax id", "inn", "инн", "бин", "иин", "terminal", "терминал", "address", "адрес", "телефон", "telephone", "date", "дата", "发票", "收据", "税号", "订单号"]
}
