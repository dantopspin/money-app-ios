import Foundation

/// Every payment as CSV that opens in Numbers, Excel and Google Sheets, and that
/// `CSVImporter` reads back. Amounts are plain decimals with a dot; money out is negative.
enum CSVExporter {
    static func csv(payments: [Payment], cards: [Card], customCategories: [CustomCategory] = []) -> String {
        let cardNames = Dictionary(uniqueKeysWithValues: cards.map { ($0.id, $0.name) })
        var lines = ["Date,Amount,Currency,Type,What for,Card,Description,Destination account,Destination amount,Destination currency"]
        for payment in payments.oldestFirst() {
            let sign = payment.kind == .moneyOut ? "-" : ""
            let fields = [
                isoDate(payment.date),
                sign + plain(payment.amount),
                payment.amount.currencyCode,
                typeName(payment.kind),
                customCategories.first { $0.category == payment.category }?.name ?? String(localized: payment.category.title),
                cardNames[payment.cardID] ?? "",
                payment.note,
                payment.destinationCardID.flatMap { cardNames[$0] } ?? "",
                payment.destinationAmount.map { plain($0) } ?? "",
                payment.destinationAmount?.currencyCode ?? "",
            ]
            lines.append(fields.map(escape).joined(separator: ","))
        }
        return lines.joined(separator: "\n") + "\n"
    }

    static func plain(_ money: Money) -> String {
        let digits = money.fractionDigits
        let magnitude = abs(money.minorUnits)
        var scale = 1
        for _ in 0..<digits { scale *= 10 }
        guard digits > 0 else { return "\(magnitude)" }
        var fraction = "\(magnitude % scale)"
        while fraction.count < digits { fraction = "0" + fraction }
        return "\(magnitude / scale).\(fraction)"
    }

    static func escape(_ field: String) -> String {
        guard field.contains(where: { $0 == "," || $0 == "\"" || $0 == "\n" }) else { return field }
        return "\"" + field.replacing("\"", with: "\"\"") + "\""
    }

    private static func typeName(_ kind: Payment.Kind) -> String {
        switch kind {
        case .moneyOut: "expense"
        case .moneyIn: "income"
        case .move: "move"
        }
    }

    private static func isoDate(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = .current
        formatter.dateFormat = "yyyy-MM-dd HH:mm"
        return formatter.string(from: date)
    }
}
