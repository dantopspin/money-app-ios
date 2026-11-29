import Foundation

/// Opens the Wallet stack, with one card already raised or none.
struct WalletRoute: Hashable, Identifiable {
    let cardID: Card.ID?

    var id: String { cardID?.uuidString ?? "all" }

    init(filter: CardFilter) {
        switch filter {
        case .all: cardID = nil
        case .card(let id): cardID = id
        }
    }
}
