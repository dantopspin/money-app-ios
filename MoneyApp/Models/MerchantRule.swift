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
