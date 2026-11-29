import Foundation

/// What a card tile in the Today stack shows, including the virtual "All cards".
struct CardSummary: Identifiable, Hashable, Sendable {
    let id: CardFilter
    let name: String
    let balance: Money
    let tint: Card.Tint
    let lastFour: String?
    /// Overrides "Money you have", e.g. "All cards at today's rate".
    var caption: String? = nil
}
