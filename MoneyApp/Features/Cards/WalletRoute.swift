import Foundation

/// Opens the Wallet stack, with one card already raised or none.
struct WalletRoute: Hashable, Identifiable {
    let cardID: Card.ID?
    /// The carousel tile it zooms out of.
    let source: CardFilter

    var id: String { cardID?.uuidString ?? "all" }

    init(filter: CardFilter) {
        source = filter
        switch filter {
        case .all: cardID = nil
        case .card(let id): cardID = id
        }
    }
}
