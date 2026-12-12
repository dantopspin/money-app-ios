import Foundation

/// Turns "Coffee 4.50, taxi 12 and Netflix 10.99 every month" into three payments.
///
/// Rules, in order:
/// 1. Split into chunks on ", " ";" " and " " then " and sentence ends.
///    "4,50" (no space) stays a decimal comma.
/// 2. Each chunk needs a number; chunks without one are dropped.
/// 3. Income words (salary, got paid, refund…) make it money in.
/// 4. "every week/month/year", "weekly", "monthly"… make it repeat.
/// 5. What's left, minus filler words, is the note; keywords pick "what for".
enum SpokenPaymentParser {
    static func parse(_ sentence: String, fractionDigits: Int) -> [SpokenPayment] {
        chunks(of: sentence).compactMap { parseChunk($0, fractionDigits: fractionDigits) }
    }

    // MARK: Splitting

    static func chunks(of sentence: String) -> [String] {
        let separators = #/,\s+|;|\s+and\s+|\s+then\s+|\s+plus\s+|\s+и\s+|\s+потом\s+|\s+және\s+|\.\s+|\n/#.ignoresCase()
        return sentence
            .split(separator: separators)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines.union(.punctuationCharacters)) }
            .filter { !$0.isEmpty }
    }

    // MARK: One chunk

    static func parseChunk(_ chunk: String, fractionDigits: Int) -> SpokenPayment? {
        guard (0...9).contains(fractionDigits) else { return nil }
        let numberPattern = #/(\d+(?:\s\d{3})*)(?:[.,](\d{1,3}))?/#
        guard let match = chunk.firstMatch(of: numberPattern) else { return nil }

        let wholeDigits = match.output.1.filter(\.isNumber)
        guard var whole = Int(wholeDigits) else { return nil }
        var fraction = match.output.2.map(String.init) ?? ""
        // "10,500" or "10.500" with three digits is a thousands group, unless the
        // currency itself has three decimals.
        if fraction.count == 3, fractionDigits != 3, let thousands = Int(fraction) {
            let (scaled, overflow) = whole.multipliedReportingOverflow(by: 1_000)
            guard !overflow else { return nil }
            let (combined, additionOverflow) = scaled.addingReportingOverflow(thousands)
            guard !additionOverflow else { return nil }
            whole = combined
            fraction = ""
        }
        fraction = String(fraction.prefix(fractionDigits))
        while fraction.count < fractionDigits { fraction += "0" }
        var scale = 1
        for _ in 0..<fractionDigits { scale *= 10 }
        let (scaled, overflow) = whole.multipliedReportingOverflow(by: scale)
        guard !overflow, let fractionValue = Int(fraction.isEmpty ? "0" : fraction) else { return nil }
        let (minor, additionOverflow) = scaled.addingReportingOverflow(fractionValue)
        guard !additionOverflow, minor > 0 else { return nil }

        var rest = chunk
        rest.removeSubrange(match.range)
        let lower = rest.lowercased()

        let kind: Payment.Kind = incomeWords.contains(where: { lower.contains($0) }) ? .moneyIn : .moneyOut
        let repeats = repeatRules.first(where: { rule in rule.words.contains(where: { lower.contains($0) }) })?.repeats

        var note = lower
        for phrase in removablePhrases {
            note = note.replacing(phrase, with: " ")
        }
        note = note
            .split(separator: " ")
            .filter { !fillerWords.contains($0.lowercased()) && !currencySymbols.contains(String($0)) }
            .joined(separator: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines.union(.punctuationCharacters).union(.symbols))
        note = note.prefix(1).uppercased() + note.dropFirst()

        let category = kind == .moneyIn ? SpendCategory.income : guessCategory(for: note.lowercased())
        return SpokenPayment(note: note, minorUnits: minor, kind: kind, category: category, repeats: repeats)
    }

    static func guessCategory(for note: String) -> SpendCategory {
        for (category, words) in categoryWords where words.contains(where: { note.contains($0) }) {
            return category
        }
        return .other
    }

    // MARK: Word lists (English first; add more languages alongside)

    private static let incomeWords = ["salary", "got paid", "paid me", "income", "refund", "wages", "bonus", "earned", "received", "pay day", "payday", "зарплат", "аванс", "доход", "перевели", "получил", "жалақы", "табыс", "алдым"]

    private static let repeatRules: [(words: [String], repeats: Bill.Repeat)] = [
        (["every two weeks", "every 2 weeks", "fortnightly", "biweekly"], .everyTwoWeeks),
        (["every week", "weekly", "a week", "каждую неделю", "еженедельно", "апта сайын"], .weekly),
        (["every three months", "every 3 months", "quarterly"], .everyThreeMonths),
        (["every month", "monthly", "a month", "per month", "каждый месяц", "ежемесячно", "ай сайын"], .monthly),
        (["every year", "yearly", "a year", "annually", "per year"], .yearly),
    ]

    /// Phrases removed from the note before filler words.
    private static let removablePhrases: [String] = [
        "every two weeks", "every 2 weeks", "every three months", "every 3 months",
        "every week", "every month", "every year", "per month", "per year", "a month", "a year", "a week",
        "got paid", "paid me", "pay day", "каждую неделю", "еженедельно", "каждый месяц", "ежемесячно",
        "апта сайын", "ай сайын",
    ]

    private static let fillerWords: Set<String> = [
        "for", "on", "at", "the", "a", "an", "i", "spent", "paid", "pay", "bought", "was", "is", "it", "my",
        "pounds", "pound", "quid", "dollars", "dollar", "bucks", "euros", "euro", "pence", "cents", "p",
        "weekly", "monthly", "yearly", "annually", "quarterly", "fortnightly", "biweekly", "today", "yesterday", "тенге", "рублей", "рубля", "рубль", "на", "за", "сегодня", "вчера", "потратил", "купил", "теңге", "бүгін", "кеше", "жұмсадым",
    ]

    private static let currencySymbols: Set<String> = ["£", "$", "€", "₸", "₽", "₹", "¥"]

    private static let categoryWords: [(SpendCategory, [String])] = [
        (.eatingOut, ["coffee", "lunch", "dinner", "breakfast", "cafe", "café", "restaurant", "pizza", "burger", "takeaway", "drinks", "beer", "pub", "starbucks", "pret", "mcdonald", "кафе", "ресторан", "кофе"]),
        (.groceries, ["grocer", "food shop", "supermarket", "tesco", "sainsbury", "aldi", "lidl", "asda", "waitrose", "market", "milk", "bread", "продукт", "еда", "еду", "супермаркет"]),
        (.transport, ["taxi", "uber", "bolt", "bus", "train", "tube", "metro", "petrol", "fuel", "parking", "ticket", "flight", "такси", "транспорт", "метро", "автобус"]),
        (.bills, ["rent", "phone", "electric", "energy", "gas bill", "water", "internet", "wifi", "insurance", "council", "аренд", "коммунал", "связь", "связи", "подписк"]),
        (.fun, ["netflix", "spotify", "cinema", "movie", "game", "concert", "youtube", "disney", "apple music", "gym"]),
        (.health, ["pharmacy", "doctor", "dentist", "medicine", "vitamins", "здоров", "аптек", "лекарств"]),
        (.shopping, ["clothes", "shoes", "amazon", "book", "gift", "zara", "h&m"]),
        (.home, ["ikea", "furniture", "cleaning", "repair"]),
    ]
}
