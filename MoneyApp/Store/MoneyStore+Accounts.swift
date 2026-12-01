import Foundation

extension MoneyStore {
    // MARK: Cards

    func upsertCard(_ card: Card) {
        if let index = cards.firstIndex(where: { $0.id == card.id }) {
            cards[index] = card
        } else {
            cards.append(card)
        }
        refreshOpeningCash()
        persist()
    }

    /// Deletes a card and its payments. The last card can't be deleted.
    func deleteCard(id: Card.ID) {
        guard cards.count > 1 else { return }
        if lastChange?.payment.cardID == id {
            clearUndo()
        }
        cards.removeAll { $0.id == id }
        payments.removeAll { $0.cardID == id }
        checkItems.removeAll { $0.suggestedCardID == id }
        if defaultCardID == id { defaultCardID = nil }
        refreshOpeningCash()
        persist()
    }

    func setSpendable(_ isSpendable: Bool, forCardID id: Card.ID) {
        guard let index = cards.firstIndex(where: { $0.id == id }) else { return }
        guard cards[index].isSpendable != isSpendable else { return }
        cards[index].isSpendable = isSpendable
        refreshOpeningCash()
        persist()
    }

    // MARK: Debts and your total

    func upsertDebt(_ debt: Debt) {
        if let index = debts.firstIndex(where: { $0.id == debt.id }) {
            debts[index] = debt
        } else {
            debts.append(debt)
        }
        persist()
    }

    func settle(_ debt: Debt) {
        guard let index = debts.firstIndex(where: { $0.id == debt.id }) else { return }
        debts[index].settledOn = now
        persist()
    }

    func deleteDebt(_ debt: Debt) {
        debts.removeAll { $0.id == debt.id }
        persist()
    }

    func upsertThing(_ thing: OwnedThing) {
        if let index = things.firstIndex(where: { $0.id == thing.id }) {
            things[index] = thing
        } else {
            things.append(thing)
        }
        persist()
    }

    func deleteThing(_ thing: OwnedThing) {
        things.removeAll { $0.id == thing.id }
        persist()
    }

    func openDebtsTotal(_ direction: Debt.Direction) -> Money {
        let total = debts
            .filter { $0.isOpen && $0.direction == direction }
            .reduce(0) { $0.addingClamped(toPlanCurrency($1.amount)?.minorUnits ?? 0) }
        return Money(minorUnits: total, currencyCode: currencyCode)
    }

    var netWorth: NetWorth {
        NetWorth.compute(cardBalances: cards.map(balance(of:)), things: things, debts: debts, currencyCode: currencyCode) { money in
            rates?.convert(money, to: currencyCode)
        }
    }
}
