import Foundation

/// What a card tile in the Today stack shows, including the virtual "All cards".
struct CardSummary: Identifiable, Hashable, Sendable {
    let id: CardFilter
    let name: String
    let balance: Money
    let tint: Card.Tint
    let lastFour: String?
}
