import Foundation

/// Reads payments from CSV exports of banks and other money apps.
///
/// - Delimiter: comma, semicolon or tab, whichever the header uses most.
/// - Columns are found by header name (English and Russian), in any order:
///   date; amount, or separate debit/credit (paid out/paid in); description;
///   category; type (expense/income).
/// - Amounts: "£1,234.56", "1 234,56 ₸", "-12.50", "(12.50)".
/// - Dates: ISO, dd/MM/yyyy, MM/dd/yyyy, dd.MM.yyyy. The first format that reads
///   every row wins, else the one that reads most, so 03/04 is decided by the whole file, not guessed per row.
enum CSVImporter {
    struct Result: Sendable {
        var rows: [ImportedRow]
        /// Lines that couldn't be read (no date or no amount).
        var skippedLines: Int
    }

    enum ImportError: Error, Equatable {
        case empty
        case noDateColumn
        case noAmountColumn
        case ambiguousAmounts
        case unreadableDates
    }

    static func parse(_ text: String, fractionDigits: Int, customCategories: [CustomCategory] = []) throws(ImportError) -> Result {
        // UTF-8 spreadsheet exports may start with a byte-order mark.
        let text = text.hasPrefix("\u{FEFF}") ? String(text.dropFirst()) : text
        let delimiter = detectDelimiter(String(text.prefix { !$0.isNewline }))
        let lines = splitRecords(in: text, delimiter: delimiter)
            .filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }
        guard let headerLine = lines.first, lines.count > 1 else { throw .empty }

        let header = fields(of: headerLine, delimiter: delimiter).map { $0.lowercased().trimmingCharacters(in: .whitespaces) }
        let columns = Columns(header: header)
        let isKoppiExport = header.last == "koppi csv v1"
        func textField(_ value: String) -> String {
            isKoppiExport ? CSVExporter.unprotectText(value) : value
        }
        guard let dateColumn = columns.date else { throw .noDateColumn }
        guard !columns.ambiguousAmounts else { throw .ambiguousAmounts }
        guard columns.amount != nil || columns.debit != nil || columns.credit != nil else { throw .noAmountColumn }

        let records = lines.dropFirst().map { fields(of: $0, delimiter: delimiter) }
        let rawDates = records.map { $0[safe: dateColumn] ?? "" }
        guard let dateFormat = chooseDateFormat(for: rawDates.filter { !$0.isEmpty }) else { throw .unreadableDates }

        let dateFormatter = makeFormatter(dateFormat)
        var rows: [ImportedRow] = []
        var skipped = 0
        for record in records {
            let type = columns.type.flatMap { record[safe: $0] }?.lowercased() ?? ""
            // A single-card CSV import cannot safely reconstruct both sides of a transfer.
            if ["move", "transfer", "internal transfer", "перевод"].contains(type) {
                skipped += 1
                continue
            }
            let code = columns.currency.flatMap { record[safe: $0] }?.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
            if let code, !code.isEmpty, !Locale.commonISOCurrencyCodes.contains(code) {
                skipped += 1
                continue
            }
            if let declared = columns.amountCurrency, let code, !code.isEmpty, code != declared {
                skipped += 1
                continue
            }
            let sourceCurrency = code.flatMap { $0.isEmpty ? nil : $0 } ?? columns.amountCurrency
            let digits = sourceCurrency.map { CurrencyInfo.fractionDigits(for: $0) } ?? fractionDigits
            guard
                let date = dateFormatter.date(from: (record[safe: dateColumn] ?? "").trimmingCharacters(in: .whitespaces)),
                let signed = signedAmount(record, columns: columns, fractionDigits: digits),
                signed != 0
            else {
                skipped += 1
                continue
            }
            let note = textField(columns.note.flatMap { record[safe: $0] } ?? "")
            let categoryText = textField(columns.category.flatMap { record[safe: $0] } ?? "").lowercased()
            let isIn = signed > 0
            let normalized = categoryText.trimmingCharacters(in: .whitespacesAndNewlines)
            let custom = customCategories.first { $0.isIncome == isIn && $0.name.compare(normalized, options: [.caseInsensitive, .diacriticInsensitive]) == .orderedSame }
            let builtIn = (isIn ? SpendCategory.incoming : SpendCategory.spending).first {
                String(localized: $0.title).caseInsensitiveCompare(normalized) == .orderedSame || $0.rawValue.caseInsensitiveCompare(normalized) == .orderedSame
            }
            let category: SpendCategory = custom?.category ?? builtIn ?? (isIn ? .income : SpokenPaymentParser.guessCategory(for: (categoryText + " " + note).lowercased()))
            rows.append(ImportedRow(date: date, minorUnits: abs(signed), isMoneyIn: isIn, note: note, category: category, currencyCode: sourceCurrency))
        }
        return Result(rows: rows, skippedLines: skipped)
    }

    /// Decode common spreadsheet encodings, preferring explicit BOMs.
    static func decode(_ data: Data) -> String? {
        if data.starts(with: [0xFF, 0xFE]) || data.starts(with: [0xFE, 0xFF]) {
            return String(data: data, encoding: .utf16)
        }
        if data.contains(0) {
            if let text = String(data: data, encoding: .utf16LittleEndian), text.contains("\n"), !text.contains("\0") { return text }
            if let text = String(data: data, encoding: .utf16BigEndian), text.contains("\n"), !text.contains("\0") { return text }
        }
        return String(data: data, encoding: .utf8) ?? String(data: data, encoding: .windowsCP1251)
    }

    // MARK: Columns

    struct Columns {
        var date: Int?
        var amount: Int?
        var amountCurrency: String?
        var ambiguousAmounts = false
        var debit: Int?
        var credit: Int?
        var note: Int?
        var category: Int?
        var type: Int?
        var currency: Int?

        init(header: [String]) {
            func find(_ names: [String]) -> Int? {
                header.firstIndex { field in names.contains(field) }
                    ?? header.firstIndex { field in names.contains { field.contains($0) } }
            }
            date = find(["date", "transaction date", "completed date", "started date", "posted", "posting date", "дата", "дата операции"])
            // Never infer a monetary field from an account name such as "Credit Card".
            var units: [Int: String] = [:]
            let normalized = header.enumerated().map { index, field in
                let (name, unit) = Self.splitUnit(field)
                units[index] = unit
                return name
            }
            func matches(_ names: Set<String>) -> [Int] {
                normalized.indices.filter { names.contains(normalized[$0]) }
            }
            let debits = matches(["debit", "debit amount", "paid out", "money out", "withdrawal", "withdrawal amount", "расход", "списание", "сумма списания"])
            let credits = matches(["credit", "credit amount", "paid in", "money in", "deposit", "deposit amount", "приход", "зачисление", "сумма зачисления"])
            let amounts = matches(["amount", "transaction amount", "payment amount", "signed amount", "sum", "value", "сумма", "сумма операции"])
            debit = debits.first
            credit = credits.first
            // Some banks (Monzo) repeat a signed amount as an in/out pair. The pair alone
            // says both how much and which way.
            let hasPair = debit != nil && credit != nil
            amount = hasPair ? nil : amounts.first
            let used = debits + credits + (hasPair ? [] : amounts)
            let codes = Set(used.compactMap { units[$0] })
            amountCurrency = codes.first
            ambiguousAmounts = codes.count > 1 || debits.count > 1 || credits.count > 1 || (!hasPair && amounts.count > 1)
                || (amount != nil && (credit != nil || debit != nil))
            note = find(["description", "merchant", "payee", "name", "note", "details", "reference", "memo", "описание", "назначение"])
            category = find(["category", "what for", "категория"])
            type = find(["type", "тип"])
            currency = header.firstIndex { ["currency", "currency code", "валюта"].contains($0) }
        }

        /// "amount (usd)", "amount usd" and "amount ($)" are all "amount"; a code also
        /// says what the column is in. Any other suffix stays part of the name.
        private static func splitUnit(_ field: String) -> (name: String, currency: String?) {
            var words = field
                .replacing("(", with: " (").replacing("[", with: " [")
                .split { $0.isWhitespace || $0 == "_" || $0 == "-" }
                .map(String.init)
            guard words.count > 1, let suffix = words.last else { return (words.joined(separator: " "), nil) }
            let unit = suffix.trimmingCharacters(in: CharacterSet(charactersIn: "()[]")).uppercased()
            let isCode = Locale.commonISOCurrencyCodes.contains(unit)
            let isSign = unit.count == 1 && unit.unicodeScalars.allSatisfy { $0.properties.generalCategory == .currencySymbol }
            if isCode || isSign { words.removeLast() }
            return (words.joined(separator: " "), isCode ? unit : nil)
        }
    }

    /// Money out is negative, money in positive.
    static func signedAmount(_ record: [String], columns: Columns, fractionDigits: Int) -> Int? {
        if columns.debit != nil || columns.credit != nil {
            func value(_ index: Int?) -> Int? {
                guard let index, let field = record[safe: index], !field.isEmpty, field != "-" else { return 0 }
                return parseAmount(field, fractionDigits: fractionDigits)
            }
            guard let debit = value(columns.debit), let credit = value(columns.credit),
                  debit == 0 || credit == 0 else { return nil }
            return debit != 0 ? -abs(debit) : abs(credit)
        }
        guard let amountIndex = columns.amount, let amount = parseAmount(record[safe: amountIndex] ?? "", fractionDigits: fractionDigits) else {
            return nil
        }
        if let typeIndex = columns.type {
            let type = (record[safe: typeIndex] ?? "").lowercased()
            let tokens = Set(type.split { !$0.isLetter }.map(String.init))
            if ["expense", "debit", "spending", "расход"].contains(where: { type.contains($0) }) || tokens.contains("out") {
                return -abs(amount)
            }
            if ["income", "credit", "доход"].contains(where: { type.contains($0) }) || tokens.contains("in") {
                return abs(amount)
            }
        }
        return amount
    }

    // MARK: Amounts

    /// Minor units, signed. Handles "-12.50", "£-12.50", "12.50-" and "(12.50)"; a reference after the amount adds nothing.
    static func parseAmount(_ raw: String, fractionDigits: Int) -> Int? {
        guard (0...9).contains(fractionDigits) else { return nil }
        let trimmed = raw.trimmingCharacters(in: .whitespaces)
        guard let number = number(in: trimmed) else { return nil }
        let kept = number.text
        // The sign sits beside the number: "-12.50", "£-12.50", "12.50-", "(12.50)".
        // A hyphen further on ("12.50 ref A-") is part of a reference, not a sign.
        let leading = number.before.trimmingCharacters(in: .whitespaces)
        let trailing = number.after.trimmingCharacters(in: .whitespaces)
        let isNegative = (leading.hasPrefix("(") && trailing.hasPrefix(")"))
            || leading.hasPrefix("-") || leading.hasPrefix("−")
            || leading.hasSuffix("-") || leading.hasSuffix("−")
            || trailing.hasPrefix("-") || trailing.hasPrefix("−")

        var wholePart = kept
        var fractionPart = ""
        let lastComma = kept.lastIndex(of: ",")
        let lastDot = kept.lastIndex(of: ".")
        let separator: String.Index? = switch (lastComma, lastDot) {
        case let (comma?, dot?):
            max(comma, dot)
        case let (comma?, nil):
            if kept.count(where: { $0 == "," }) > 1 {
                nil
            } else {
                kept.distance(from: comma, to: kept.endIndex) - 1 == 3 && fractionDigits != 3 ? nil : comma
            }
        case let (nil, dot?):
            if kept.count(where: { $0 == "." }) > 1 {
                nil
            } else {
                kept.distance(from: dot, to: kept.endIndex) - 1 == 3 && fractionDigits != 3 ? nil : dot
            }
        case (nil, nil):
            nil
        }
        if let separator {
            wholePart = String(kept[..<separator])
            fractionPart = String(kept[kept.index(after: separator)...])
        }
        let wholeDigits = wholePart.filter(\.isNumber)
        guard let whole = Int(wholeDigits.isEmpty ? "0" : wholeDigits) else { return nil }
        var fraction = String(fractionPart.filter(\.isNumber).prefix(fractionDigits))
        while fraction.count < fractionDigits { fraction += "0" }
        var scale = 1
        for _ in 0..<fractionDigits { scale *= 10 }
        let (scaled, scaleOverflow) = whole.multipliedReportingOverflow(by: scale)
        guard !scaleOverflow, let fractionValue = Int(fraction.isEmpty ? "0" : fraction) else { return nil }
        let (minor, additionOverflow) = scaled.addingReportingOverflow(fractionValue)
        guard !additionOverflow else { return nil }
        return isNegative ? -minor : minor
    }

    /// The first number in the text, as digits, commas and dots. It ends where the
    /// number does, so a reference after it ("12.5 ref A-1") adds no digits.
    ///
    /// A comma or dot belongs to it between two digits, or before the first one
    /// (".50", but not "Rs.500"). A space does only where it groups thousands:
    /// "1 234,56" is one number, "12.50 123" is a number and something else.
    private static func number(in text: String) -> (text: String, before: String, after: String)? {
        let characters = Array(text)
        guard let first = characters.firstIndex(where: \.isNumber) else { return nil }
        func isDigit(_ index: Int) -> Bool { characters.indices.contains(index) && characters[index].isNumber }

        var kept = ""
        var start = first
        if first > 0, ".,".contains(characters[first - 1]), first == 1 || !characters[first - 2].isLetter {
            kept.append(characters[first - 1])
            start = first - 1
        }
        /// Digits since the last space, while a space may still group them.
        var group: Int? = kept.isEmpty ? 0 : nil
        var index = first
        while index < characters.count {
            let character = characters[index]
            if character.isNumber {
                kept.append(character)
                group = group.map { $0 + 1 }
            } else if ".,".contains(character), isDigit(index + 1) {
                kept.append(character)
                group = nil
            } else if "'’".contains(character), isDigit(index + 1) {
                group = nil
            } else if character.isWhitespace, let digits = group, (1...3).contains(digits),
                      isDigit(index + 1), isDigit(index + 2), isDigit(index + 3), !isDigit(index + 4) {
                group = 0
            } else {
                break
            }
            index += 1
        }
        return (kept, String(characters[..<start]), String(characters[index...]))
    }

    // MARK: Dates

    static let dateFormats = [
        "yyyy-MM-dd'T'HH:mm:ssXXXXX", "yyyy-MM-dd'T'HH:mm:ss.SSSXXXXX",
        "yyyy-MM-dd HH:mm:ss", "yyyy-MM-dd HH:mm", "yyyy-MM-dd", "yyyy/MM/dd",
        "dd/MM/yyyy HH:mm", "dd/MM/yyyy", "MM/dd/yyyy", "dd.MM.yyyy HH:mm", "dd.MM.yyyy", "dd-MM-yyyy", "d MMM yyyy",
    ]

    /// Prefers the first format that parses every row cleanly; if a bank export
    /// includes a summary/footer row, falls back to the format matching the most rows.
    static func chooseDateFormat(for samples: [String]) -> String? {
        let trimmed = samples.map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        guard !trimmed.isEmpty else { return nil }

        var bestFormat: String?
        var bestCount = 0
        for format in dateFormats {
            let formatter = makeFormatter(format)
            let matches = trimmed.count { formatter.date(from: $0) != nil }
            if matches == trimmed.count { return format }
            if matches > bestCount {
                bestCount = matches
                bestFormat = format
            }
        }
        return bestCount > 0 ? bestFormat : nil
    }

    /// Fixed formats for reading files, so en_US_POSIX on purpose.
    static func makeFormatter(_ format: String) -> DateFormatter {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = format
        formatter.isLenient = false
        return formatter
    }

    // MARK: Fields

    static func detectDelimiter(_ header: String) -> Character {
        let candidates: [Character] = [",", ";", "\t"]
        return candidates.max { lhs, rhs in
            header.count { $0 == lhs } < header.count { $0 == rhs }
        } ?? ","
    }

    /// Splits the file into records. A line break inside a quoted field stays in the
    /// field, so a note our own export wrote over two lines comes back whole. A quote
    /// only opens a field at its start; a stray one mid-field ("5\" screen") is text.
    static func splitRecords(in text: String, delimiter: Character) -> [String] {
        var result: [String] = []
        var current = ""
        var inQuotes = false
        var index = text.startIndex
        while index < text.endIndex {
            let character = text[index]
            if inQuotes {
                current.append(character)
                if character == "\"" {
                    let next = text.index(after: index)
                    if next < text.endIndex, text[next] == "\"" {
                        current.append("\"")
                        index = next
                    } else {
                        inQuotes = false
                    }
                }
            } else if character == "\"" {
                let previous = current.last { $0 != " " }
                if previous == nil || previous == delimiter { inQuotes = true }
                current.append(character)
            } else if character.isNewline {
                result.append(current)
                current = ""
            } else {
                current.append(character)
            }
            index = text.index(after: index)
        }
        result.append(current)
        return result
    }

    /// Splits one line, honouring double quotes ("Coffee, large" stays one field).
    static func fields(of line: String, delimiter: Character) -> [String] {
        var result: [String] = []
        var current = ""
        var inQuotes = false
        var iterator = line.makeIterator()
        while let character = iterator.next() {
            if character == "\"" {
                if inQuotes, let next = iterator.next() {
                    if next == "\"" {
                        current.append("\"")
                    } else {
                        inQuotes = false
                        if next == delimiter {
                            result.append(current)
                            current = ""
                        } else {
                            current.append(next)
                        }
                    }
                } else if inQuotes {
                    // Closing quote at the end of the line.
                    inQuotes = false
                } else if current.trimmingCharacters(in: .whitespaces).isEmpty {
                    inQuotes = true
                } else {
                    // A quote mid-field ("5\" screen") is part of the text.
                    current.append(character)
                }
            } else if character == delimiter, !inQuotes {
                result.append(current)
                current = ""
            } else {
                current.append(character)
            }
        }
        result.append(current)
        return result.map { $0.trimmingCharacters(in: .whitespaces) }
    }
}

extension Array {
    subscript(safe index: Int) -> Element? {
        indices.contains(index) ? self[index] : nil
    }
}
