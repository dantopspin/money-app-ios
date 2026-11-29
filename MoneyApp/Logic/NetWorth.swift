import Foundation

/// "Your total": everything you have minus everything you owe, live.
/// Traty asks for a manual monthly snapshot; this updates with every payment.
struct NetWorth: Equatable, Sendable {
    let cards: Int
    let things: Int
    let owedToYou: Int
    let youOwe: Int
    /// Items in other currencies that aren't counted (no exchange rates yet).
    let skippedOtherCurrency: Int

    var total: Int { cards + things + owedToYou - youOwe }

    static func compute(cardBalances: [Money], things: [OwnedThing], debts: [Debt], currencyCode: String) -> NetWorth {
        var skipped = 0
        func sum(_ amounts: [Money]) -> Int {
            amounts.reduce(0) { total, money in
                guard money.currencyCode == currencyCode else {
                    skipped += 1
                    return total
                }
                return total + money.minorUnits
            }
        }
        let open = debts.filter(\.isOpen)
        let cards = sum(cardBalances)
        let owned = sum(things.map(\.value))
        let owedToYou = sum(open.filter { $0.direction == .owedToMe }.map(\.amount))
        let youOwe = sum(open.filter { $0.direction == .iOwe }.map(\.amount))
        return NetWorth(cards: cards, things: owned, owedToYou: owedToYou, youOwe: youOwe, skippedOtherCurrency: skipped)
    }
}
