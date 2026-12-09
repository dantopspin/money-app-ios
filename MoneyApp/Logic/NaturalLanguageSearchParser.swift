import Foundation

/// Deterministic, on-device natural-language search parser for History (EN, RU, KK).
/// Extracts categories, transaction types, date ranges, currencies, and amount comparisons
/// while preserving remaining merchant/keyword text for fast indexed search.
enum NaturalLanguageSearchParser {
    enum AmountCondition: Hashable, Sendable {
        case greaterThan(Decimal)
        case lessThan(Decimal)
        case between(Decimal, Decimal)

        func matches(_ money: Money) -> Bool {
            let value = money.decimalValue
            switch self {
            case .greaterThan(let threshold): return value >= threshold
            case .lessThan(let threshold): return value <= threshold
            case .between(let low, let high): return value >= min(low, high) && value <= max(low, high)
            }
        }
    }

    enum Condition: Hashable, Identifiable, Sendable {
        case category(SpendCategory)
        case kind(HistoryFilter)
        case dateRange(HistoryDateRange, label: String)
        case currency(String)
        case amount(AmountCondition)

        var id: String {
            switch self {
            case .category(let c): "cat:\(c.rawValue)"
            case .kind(let f): "kind:\(f.rawValue)"
            case .dateRange(_, let label): "date:\(label)"
            case .currency(let code): "cur:\(code)"
            case .amount(let cond): "amt:\(cond.hashValue)"
            }
        }
    }

    struct ParsedQuery: Equatable, Sendable {
        var remainingText: String
        var conditions: [Condition]

        var isEmpty: Bool { conditions.isEmpty }

        func filter(excluding dismissedIDs: Set<String> = []) -> NaturalSearchFilter? {
            let active = conditions.filter { !dismissedIDs.contains($0.id) }
            guard !active.isEmpty else { return nil }
            var categories: Set<SpendCategory> = []
            var kind: HistoryFilter?
            var range: HistoryDateRange?
            var currency: String?
            var amount: AmountCondition?
            for cond in active {
                switch cond {
                case .category(let c): categories.insert(c)
                case .kind(let k): kind = k
                case .dateRange(let r, _): range = r
                case .currency(let code): currency = code
                case .amount(let a): amount = a
                }
            }
            return NaturalSearchFilter(
                categories: categories,
                kind: kind,
                range: range,
                currencyCode: currency,
                amountCondition: amount
            )
        }
    }

    struct NaturalSearchFilter: Equatable, Hashable, Sendable {
        var categories: Set<SpendCategory>
        var kind: HistoryFilter?
        var range: HistoryDateRange?
        var currencyCode: String?
        var amountCondition: AmountCondition?
    }

    private static let categoryKeywords: [(pattern: String, category: SpendCategory)] = [
        // Groceries
        (#"(?iu)\b(groceries|grocery|supermarket|продукты|супермаркет|азық[\-\s]?түлік)\b"#, .groceries),
        // Eating out / coffee / restaurants
        (#"(?iu)\b(eating\s+out|restaurants?|cafes?|dining|coffee|кафе|ресторан\w*|кофе|еда|тамақ|мейрамхана|дәмхана)\b"#, .eatingOut),
        // Transport / taxi
        (#"(?iu)\b(transport|taxi|uber|transit|fuel|gas|транспорт|такси|бензин|метро|көлік|жанармай)\b"#, .transport),
        // Bills / utilities
        (#"(?iu)\b(bills?|utilities|rent|коммуналк\w*|счета|аренда|шоттар|коммунал\w*|пәтерақы)\b"#, .bills),
        // Shopping
        (#"(?iu)\b(shopping|clothes|покупки|одежда|шопинг|сатып\s+алу|киім)\b"#, .shopping),
        // Health
        (#"(?iu)\b(health|pharmacy|doctor|medical|здоровье|аптека|врач|денсаулық|дәріхана)\b"#, .health),
        // Fun / entertainment
        (#"(?iu)\b(fun|entertainment|movies?|cinema|развлечен\w*|кино|ойын[\-\s]?сауық)\b"#, .fun),
        // Home
        (#"(?iu)\b(home|household|дом|быт\w*|үй)\b"#, .home),
        // Income / salary
        (#"(?iu)\b(salary|paycheck|зарплата|жалақы)\b"#, .income),
    ]

    private static let kindKeywords: [(pattern: String, filter: HistoryFilter)] = [
        (#"(?iu)\b(transfers?|moves?|перевод\w*|аударым\w*)\b"#, .moves),
        (#"(?iu)\b(income|incomes|received|доход\w*|поступлен\w*|кіріс\w*)\b"#, .moneyIn),
        (#"(?iu)\b(expenses?|spending|spent|расход\w*|траты|шығын\w*)\b"#, .moneyOut),
    ]

    private static let currencyMap: [(pattern: String, code: String)] = [
        (#"(?i)(?<!\p{L})(USD|\$)(?!\p{L})"#, "USD"),
        (#"(?i)(?<!\p{L})(EUR|€)(?!\p{L})"#, "EUR"),
        (#"(?i)(?<!\p{L})(GBP|£)(?!\p{L})"#, "GBP"),
        (#"(?i)(?<!\p{L})(KZT|₸|тг|тенге)(?!\p{L})"#, "KZT"),
        (#"(?i)(?<!\p{L})(RUB|₽|руб)(?!\p{L})"#, "RUB"),
        (#"(?i)(?<!\p{L})(UZS)(?!\p{L})"#, "UZS"),
    ]

    static func parse(
        _ raw: String,
        now: Date,
        calendar: Calendar,
        customCategories: [CustomCategory] = []
    ) -> ParsedQuery {
        var working = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !working.isEmpty else { return ParsedQuery(remainingText: "", conditions: []) }
        var conditions: [Condition] = []

        func strip(_ pattern: String) -> NSTextCheckingResult? {
            guard let regex = try? NSRegularExpression(pattern: pattern),
                  let match = regex.firstMatch(in: working, range: NSRange(working.startIndex..., in: working)),
                  let range = Range(match.range, in: working) else { return nil }
            working.replaceSubrange(range, with: " ")
            return match
        }

        // 1. Amount comparisons (between, greater than, less than)
        let betweenPatterns = [
            #"(?iu)\b(?:between|from|от)\s+([0-9]+(?:[.,][0-9]+)?)\s+(?:and|to|до)\s+([0-9]+(?:[.,][0-9]+)?)\b"#,
            #"(?iu)\b([0-9]+(?:[.,][0-9]+)?)\s*[\-–—]\s*([0-9]+(?:[.,][0-9]+)?)\b"#,
        ]
        var foundAmount = false
        for pat in betweenPatterns {
            if let regex = try? NSRegularExpression(pattern: pat),
               let match = regex.firstMatch(in: working, range: NSRange(working.startIndex..., in: working)),
               let full = Range(match.range, in: working),
               let r1 = Range(match.range(at: 1), in: working),
               let r2 = Range(match.range(at: 2), in: working),
               let d1 = parseDecimal(String(working[r1])),
               let d2 = parseDecimal(String(working[r2])) {
                conditions.append(.amount(.between(min(d1, d2), max(d1, d2))))
                working.replaceSubrange(full, with: " ")
                foundAmount = true
                break
            }
        }
        if !foundAmount {
            let gtPatterns = [
                #"(?iu)(?:>=?|over|above|more\s+than|больше|свыше|от)\s*([0-9]+(?:[.,][0-9]+)?)"#,
                #"(?iu)([0-9]+(?:[.,][0-9]+)?)(?:-?(?:нан|нен|дан|ден|тан|тен))\s+(?:көп|жоғары|артық)"#,
            ]
            for pat in gtPatterns {
                if let regex = try? NSRegularExpression(pattern: pat),
                   let match = regex.firstMatch(in: working, range: NSRange(working.startIndex..., in: working)),
                   let full = Range(match.range, in: working),
                   let r1 = Range(match.range(at: 1), in: working),
                   let val = parseDecimal(String(working[r1])) {
                    conditions.append(.amount(.greaterThan(val)))
                    working.replaceSubrange(full, with: " ")
                    foundAmount = true
                    break
                }
            }
        }
        if !foundAmount {
            let ltPatterns = [
                #"(?iu)(?:<=?|under|below|less\s+than|меньше|ниже|до)\s*([0-9]+(?:[.,][0-9]+)?)"#,
                #"(?iu)([0-9]+(?:[.,][0-9]+)?)(?:-?(?:нан|нен|дан|ден|тан|тен))\s+(?:аз|төмен)"#,
            ]
            for pat in ltPatterns {
                if let regex = try? NSRegularExpression(pattern: pat),
                   let match = regex.firstMatch(in: working, range: NSRange(working.startIndex..., in: working)),
                   let full = Range(match.range, in: working),
                   let r1 = Range(match.range(at: 1), in: working),
                   let val = parseDecimal(String(working[r1])) {
                    conditions.append(.amount(.lessThan(val)))
                    working.replaceSubrange(full, with: " ")
                    break
                }
            }
        }

        // 2. Date ranges (EN / RU / KK)
        let today = calendar.startOfDay(for: now)
        let dateSpecs: [(String, () -> (HistoryDateRange, String))] = [
            (#"(?iu)\b(yesterday|вчера|кеше)\b"#, {
                let d = calendar.date(byAdding: .day, value: -1, to: today) ?? today
                return (HistoryDateRange(start: d, end: d), String(localized: "Yesterday"))
            }),
            (#"(?iu)\b(today|сегодня|бүгін)\b"#, {
                (HistoryDateRange(start: today, end: today), String(localized: "Today"))
            }),
            (#"(?iu)\b(last\s+7\s+days|за\s+7\s+дней|соңғы\s+7\s+күн)\b"#, {
                let s = calendar.date(byAdding: .day, value: -6, to: today) ?? today
                return (HistoryDateRange(start: s, end: today), String(localized: "Last 7 days"))
            }),
            (#"(?iu)\b(last\s+30\s+days|за\s+30\s+дней|соңғы\s+30\s+күн)\b"#, {
                let s = calendar.date(byAdding: .day, value: -29, to: today) ?? today
                return (HistoryDateRange(start: s, end: today), String(localized: "Last 30 days"))
            }),
            (#"(?iu)\b(this\s+week|на\s+этой\s+неделе|осы\s+аптада)\b"#, {
                let interval = calendar.dateInterval(of: .weekOfYear, for: today)
                let s = interval?.start ?? today
                return (HistoryDateRange(start: s, end: today), String(localized: "This week"))
            }),
            (#"(?iu)\b(last\s+week|на\s+прошлой\s+неделе|өткен\s+аптада)\b"#, {
                let prev = calendar.date(byAdding: .weekOfYear, value: -1, to: today) ?? today
                if let interval = calendar.dateInterval(of: .weekOfYear, for: prev) {
                    let end = calendar.date(byAdding: .day, value: -1, to: interval.end) ?? interval.start
                    return (HistoryDateRange(start: interval.start, end: end), String(localized: "Last week"))
                }
                return (HistoryDateRange(start: prev, end: today), String(localized: "Last week"))
            }),
            (#"(?iu)\b(this\s+month|в\s+этом\s+месяце|осы\s+айда)\b"#, {
                let interval = calendar.dateInterval(of: .month, for: today)
                return (HistoryDateRange(start: interval?.start ?? today, end: today), String(localized: "This month"))
            }),
            (#"(?iu)\b(last\s+month|в\s+прошлом\s+месяце|өткен\s+айда)\b"#, {
                let prev = calendar.date(byAdding: .month, value: -1, to: today) ?? today
                if let interval = calendar.dateInterval(of: .month, for: prev) {
                    let end = calendar.date(byAdding: .day, value: -1, to: interval.end) ?? interval.start
                    return (HistoryDateRange(start: interval.start, end: end), String(localized: "Last month"))
                }
                return (HistoryDateRange(start: prev, end: today), String(localized: "Last month"))
            }),
        ]
        for (pattern, builder) in dateSpecs {
            if strip(pattern) != nil {
                let (range, label) = builder()
                conditions.append(.dateRange(range, label: label))
                break
            }
        }

        // 3. Currency codes / symbols
        for (pattern, code) in currencyMap {
            if strip(pattern) != nil {
                conditions.append(.currency(code))
                break
            }
        }

        // 4. Transaction type (expense / income / transfer)
        for (pattern, kindFilter) in kindKeywords {
            if strip(pattern) != nil {
                conditions.append(.kind(kindFilter))
                break
            }
        }

        // 5. Built-in & custom categories
        for (pattern, category) in categoryKeywords {
            if strip(pattern) != nil {
                conditions.append(.category(category))
            }
        }
        for custom in customCategories where !custom.name.isEmpty {
            let escaped = NSRegularExpression.escapedPattern(for: custom.name)
            if strip("(?iu)\\b\(escaped)\\b") != nil {
                conditions.append(.category(custom.category))
            }
        }

        // Collapse whitespace and strip stray filler words ("in", "for", "в", "за") only if conditions were parsed.
        var cleaned = working.replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        if !conditions.isEmpty {
            cleaned = cleaned.replacingOccurrences(of: #"(?iu)^(in|for|on|at|в|за|на)\s+"#, with: "", options: .regularExpression)
                .trimmingCharacters(in: .whitespacesAndNewlines)
            if ["in", "for", "on", "at", "в", "за", "на"].contains(cleaned.lowercased()) {
                cleaned = ""
            }
        }

        return ParsedQuery(remainingText: cleaned, conditions: conditions)
    }

    private static func parseDecimal(_ raw: String) -> Decimal? {
        let normalized = raw.replacingOccurrences(of: ",", with: ".")
        guard let value = Decimal(string: normalized, locale: Locale(identifier: "en_US_POSIX")),
              !value.isNaN, value >= 0 else { return nil }
        return value
    }
}
