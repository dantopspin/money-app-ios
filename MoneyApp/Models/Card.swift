import Foundation

/// Any place money sits: bank, credit card, cash, savings, e-wallet.
struct Card: Identifiable, Hashable, Codable, Sendable {
    enum Tint: String, CaseIterable, Codable, Hashable, Sendable {
        case violet, ink, lavender, bone, mint, ocean, sun, berry
    }

    let id: UUID
    var name: String
    var currencyCode: String
    var tint: Tint
    var lastFour: String?
    /// Sets the card's starting point. It is never money in.
    var openingBalance: Int

    init(
        id: UUID = UUID(),
        name: String,
        currencyCode: String,
        tint: Tint,
        lastFour: String? = nil,
        openingBalance: Int
    ) {
        self.id = id
        self.name = name
        self.currencyCode = currencyCode
        self.tint = tint
        self.lastFour = lastFour
        self.openingBalance = openingBalance
    }
}
