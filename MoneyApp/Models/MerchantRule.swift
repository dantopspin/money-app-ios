import Foundation

/// Exact normalized note matching; never alters existing payments or overrides manual choices.
struct MerchantRule: Identifiable, Codable, Hashable, Sendable {
    var id = UUID()
    var merchant: String
    var kind: Payment.Kind
    var category: SpendCategory

    static func normalized(_ text: String) -> String {
        text.split(whereSeparator: \.isWhitespace).joined(separator: " ")
            .folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: Locale(identifier: "en_US_POSIX"))
    }

    static func match(note: String, kind: Payment.Kind, rules: [Self]) -> SpendCategory? {
        let key = normalized(note)
        guard !key.isEmpty, kind != .move else { return nil }
        return rules.first { $0.kind == kind && normalized($0.merchant) == key }?.category
    }
}

extension MerchantRule {
    /// One substituted, missing, extra or transposed character in normalized
    /// text. Keep approximate matches out of automatic categorization.
    static func closeSpelling(_ query: String, _ candidate: String) -> Bool {
        guard (5...32).contains(query.count), abs(query.count - candidate.count) <= 1,
              query.contains(where: { $0.isLetter }) else { return false }
        let a = Array(query)
        let b = Array(candidate)
        let common = min(a.count, b.count)
        guard let i = (0..<common).first(where: { a[$0] != b[$0] }) else { return a.count != b.count }
        if a.count > b.count { return a.dropFirst(i + 1).elementsEqual(b.dropFirst(i)) }
        if a.count < b.count { return b.dropFirst(i + 1).elementsEqual(a.dropFirst(i)) }
        if a.dropFirst(i + 1).elementsEqual(b.dropFirst(i + 1)) { return true }
        return i + 1 < common && a[i] == b[i + 1] && b[i] == a[i + 1] &&
            a.dropFirst(i + 2).elementsEqual(b.dropFirst(i + 2))
    }
}
