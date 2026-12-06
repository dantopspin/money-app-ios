import Foundation

/// What we could read off a receipt.
struct ReceiptReading: Equatable, Sendable {
    var merchant: String?
    /// Minor units.
    var total: Int?
    /// False when no "Total" line was found and we fell back to the biggest amount.
    /// The UI then marks the amount orange with "Check this".
    var isTotalConfident: Bool
}

/// Finds the shop and the total in recognised receipt text lines.
enum ReceiptParser {
    static func parse(lines: [String], fractionDigits: Int) -> ReceiptReading {
        let cleaned = lines.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }

        var total: Int?
        var confident = false
        for line in cleaned {
            let lower = line.lowercased()
            guard totalWords.contains(where: { lower.contains($0) }),
                  !excludedTotalWords.contains(where: { lower.contains($0) }),
                  !isTaxLine(lower),
                  let amount = amounts(in: line, fractionDigits: fractionDigits).last ?? integerTotal(in: line, fractionDigits: fractionDigits)
            else { continue }
            total = amount
            confident = true
        }
        if total == nil {
            total = cleaned.flatMap { amounts(in: $0, fractionDigits: fractionDigits) }.max()
        }

        return ReceiptReading(merchant: merchant(in: cleaned), total: total, isTotalConfident: confident)
    }

    /// Integer-only totals are accepted on explicit total lines, not arbitrary receipt IDs.
    private static func integerTotal(in line: String, fractionDigits: Int) -> Int? {
        let pattern = #/\d+(?:[ \u{00A0}\u{202F}]\d{3})*/#
        guard let match = line.matches(of: pattern).last else { return nil }
        return CSVImporter.parseAmount(String(match.output), fractionDigits: fractionDigits)
    }

    /// Every money-looking number on a line, in minor units: "12.50", "1,234.56", "1 234,56".
    static func amounts(in line: String, fractionDigits: Int) -> [Int] {
        guard (0...9).contains(fractionDigits) else { return [] }
        let pattern = #/(\d{1,3}(?:[ ,.\u{00A0}]\d{3})+|\d+)[.,](\d{2,3})\b/#
        return line.matches(of: pattern).compactMap { match in
            let whole = Int(match.output.1.filter(\.isNumber))
            var fraction = String(match.output.2.prefix(fractionDigits))
            while fraction.count < fractionDigits { fraction += "0" }
            guard let whole else { return nil }
            var scale = 1
            for _ in 0..<fractionDigits { scale *= 10 }
            let (scaled, overflow) = whole.multipliedReportingOverflow(by: scale)
            guard !overflow, let fractionValue = Int(fraction.isEmpty ? "0" : fraction) else { return nil }
            let (minor, additionOverflow) = scaled.addingReportingOverflow(fractionValue)
            return additionOverflow ? nil : minor
        }
    }

    /// The first line that reads like a name rather than a number or a heading.
    static func merchant(in lines: [String]) -> String? {
        lines.prefix(6).first { line in
            let letters = line.filter(\.isLetter).count
            let digits = line.filter(\.isNumber).count
            let lower = line.lowercased()
            return letters >= 3 && digits <= letters / 2 && !skippedHeadings.contains(where: { lower.contains($0) })
        }
        .map { line in
            line.split(separator: " ").map { $0.prefix(1).uppercased() + $0.dropFirst().lowercased() }.joined(separator: " ")
        }
    }

    private static let totalWords = [
        "total", "amount due", "balance due", "to pay", "grand total", "sum",
        "итого", "к оплате", "сумма", "barlyǵy", "барлығы", "jami", "gesamt", "summe", "totale",
    ]
    private static let excludedTotalWords = ["subtotal", "sub total", "sub-total", "change", "сдача", "items", "ндс"]

    /// "VAT 2.08" is not the total; "Total incl. VAT 12.50" is.
    private static func isTaxLine(_ lower: String) -> Bool {
        (lower.contains("vat") || lower.contains("tax")) && !lower.contains("incl")
    }
    private static let skippedHeadings = ["receipt", "tax invoice", "invoice", "welcome", "чек", "кассовый", "thank"]
}
