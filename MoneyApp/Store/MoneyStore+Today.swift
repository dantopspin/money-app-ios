import Foundation

/// What Today shows beyond the daily number: Log again, the stack's cards and the bills.
extension MoneyStore {
    /// The cards money can be logged to from Today: the ones you live on.
    var quickLogCards: [Card] {
        cards.filter(\.isSpendable)
    }

    /// The card Log again saves to. The stored choice while it is still a card you
    /// live on; otherwise the default card if you live on it; otherwise the first one.
    func quickLogTarget(storedID: String) -> Card? {
        let spendable = quickLogCards
        if let id = UUID(uuidString: storedID), let chosen = spendable.first(where: { $0.id == id }) { return chosen }
        if let fallback = defaultCard, fallback.isSpendable { return fallback }
        return spendable.first
    }

    /// The pills for a card in `currencyCode`: see `QuickLogRanking`.
    func quickLogItems(currencyCode: String, limit: Int = 3) -> [QuickLogItem] {
        QuickLogRanking.items(from: payments, currencyCode: currencyCode, now: now, calendar: calendar, limit: limit)
    }

    /// The cards a pill can be logged to just this once (its long-press menu):
    /// every other card you live on in the pill's currency.
    func quickLogAlternatives(for item: QuickLogItem, excluding cardID: Card.ID) -> [Card] {
        quickLogCards.filter { $0.id != cardID && $0.currencyCode == item.template.amount.currencyCode }
    }

    /// Logs a copy of `template` to `cardID`, dated now. Offers Undo as "Logged …"
    /// for `Metrics.quickLogUndoWindow`. If it can't be saved (not a card you live on
    /// in that currency, or saving is blocked) it says so above the tab bar, since a
    /// one-tap action has no sheet to show a problem in.
    @discardableResult
    func quickLog(_ template: Payment, to cardID: Card.ID) -> Bool {
        guard let target = card(id: cardID), target.isSpendable,
              target.currencyCode == template.amount.currencyCode else {
            post(.paymentNeedsMatchingCard)
            return false
        }
        let payment = Payment(
            kind: .moneyOut,
            amount: template.amount,
            category: template.category,
            cardID: target.id,
            note: template.note,
            date: now
        )
        guard save(payment, isQuickLog: true) else {
            post(.paymentNeedsMatchingCard)
            return false
        }
        return true
    }

    /// The Today stack's cards. "To spend" sums the cards you live on, so with only
    /// one it would repeat that card's balance right above it: it appears from the
    /// second card you live on. Tracked cards keep their own strips either way.
    var todayStackSummaries: [CardSummary] {
        let summaries = cardSummaries
        guard cards.count(where: \.isSpendable) < 2 else { return summaries }
        return summaries.filter { $0.id != .all }
    }

    /// Due before payday: the next unpaid bills in this cycle, soonest first. Four,
    /// so the two-column grid ends on a full row; Plan has the rest.
    var billsDueBeforePayday: [Bill] {
        Array(bills.filter { !$0.isPaid && $0.dueDate < plan.end }.sorted { $0.dueDate < $1.dueDate }.prefix(4))
    }
}
