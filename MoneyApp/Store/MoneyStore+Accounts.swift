import Foundation

extension MoneyStore {
    // MARK: Cards

    /// Adds a new card or replaces the one with the same id.
    func upsertCard(_ card: Card) {
        if let index = cards.firstIndex(where: { $0.id == card.id }) {
            guard cards[index].currencyCode == card.currencyCode || !payments.contains(where: { $0.touchesCard(card.id) }) else { post(.paymentNeedsMatchingCard); return }
            cards[index] = card
        } else {
            cards.append(card)
        }
        refreshOpeningCash()
        persist()
    }

    /// Deletes a card and its payments. The last card can't be deleted.
    func deleteCard(id: Card.ID) {
        guard !isWriteBlocked, cards.count > 1, cards.contains(where: { $0.id == id }) else { return }
        if lastChange?.payment.touchesCard(id) == true {
            clearUndo()
        }
        cards.removeAll { $0.id == id }
        // Not `delete`: that reopens the bill a payment settled. The bills were
        // paid, whatever happens to the card they were paid from.
        payments.removeAll { $0.touchesCard(id) }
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
