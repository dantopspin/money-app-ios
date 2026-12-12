import Foundation

/// What Today shows beyond the daily number: Log again, the stack's cards and the bills.
extension MoneyStore {
    /// A bounded sample keeps the dashboard independent of total history size.
    /// Require activity since the last check, even after the weekly cooldown.
    func balanceCheckCandidate(after lastCheck: Date?) -> Card? {
        guard !isWriteBlocked, !sharing.isActive,
              let start = calendar.date(byAdding: .day, value: -14, to: now),
              let cooldown = calendar.date(byAdding: .day, value: -7, to: now) else { return nil }
        if let lastCheck, lastCheck > cooldown, lastCheck <= now { return nil }
        let since = lastCheck.flatMap { $0 <= now ? max(start, $0) : nil } ?? start
        var counts: [Card.ID: Int] = [:]
        for payment in payments.suffix(50) where payment.date > since && payment.date <= now {
            counts[payment.cardID, default: 0] += 1
        }
        let eligible = quickLogCards.filter { card in
            counts[card.id, default: 0] >= 5 &&
            !(card.balanceAdjustments ?? []).contains { $0.date > cooldown && $0.date <= now }
        }
        return eligible.first { $0.id == defaultCardID } ?? eligible.first
    }

    /// The cards money can be logged to from Today: the ones you live on.
    var quickLogCards: [Card] {
        activeCards.filter(\.isSpendable)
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
        let (payments, now, calendar) = (self.payments, self.now, self.calendar)
        if let cached = quickLogCache, cached.revision == revision,
           let items = cached.values[currencyCode]?[limit] { return items }
        let items = QuickLogRanking.items(from: payments, currencyCode: currencyCode, now: now, calendar: calendar, limit: limit)
        if quickLogCache?.revision != revision { quickLogCache = (revision, [:]) }
        quickLogCache?.values[currencyCode, default: [:]][limit] = items
        return items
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
    func quickLog(_ template: Payment, to cardID: Card.ID, allowTracked: Bool = false) -> Bool {
        refreshTransactionClock()
        guard let target = card(id: cardID), target.isActive, (allowTracked || target.isSpendable),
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
        todayStackSummaries(locale: AppLanguage.activeEffectiveLocale())
    }

    func todayStackSummaries(locale: Locale) -> [CardSummary] {
        // Read the inputs on cache hits too, so Observation keeps tracking them.
        _ = (cards, payments, plan, rates, now, calendar)
        if let cached = todaySummariesCache, cached.revision == revision, cached.locale == locale {
            return cached.value
        }
        let summaries = cardSummaries(locale: locale).filter { summary in
            guard case .card(let id) = summary.id else { return true }
            return card(id: id)?.isActive ?? true
        }
        let value = activeCards.count(where: \.isSpendable) < 2 ? summaries.filter { $0.id != .all } : summaries
        todaySummariesCache = (revision, locale, value, value.map(\.id))
        return value
    }

    var todayStackIDs: [CardFilter] {
        _ = todayStackSummaries
        return todaySummariesCache?.ids ?? []
    }

    /// The raised panel only displays three rows; single-pass O(N) top-3 selection
    /// matching `newestFirst()` order (including equal-date reverse store order).
    func recentPayments(for filter: CardFilter) -> [Payment] {
        let payments = self.payments
        let cutoff = effectiveDateCutoff
        if let cached = recentPaymentsCache, cached.revision == revision,
           let value = cached.values[filter] { return value }
        var top: [(index: Int, payment: Payment)] = []
        top.reserveCapacity(4)
        for (index, payment) in payments.enumerated() where payment.date < cutoff && filter.includes(payment) {
            if top.count == 3 {
                let tail = top[2]
                if payment.date < tail.payment.date { continue }
            }
            var insertAt = top.count
            for i in 0..<top.count {
                let existing = top[i]
                if payment.date > existing.payment.date || (payment.date == existing.payment.date && index > existing.index) {
                    insertAt = i
                    break
                }
            }
            if insertAt < 3 {
                top.insert((index, payment), at: insertAt)
                if top.count > 3 { top.removeLast() }
            }
        }
        let value = top.map(\.payment)
        if recentPaymentsCache?.revision != revision { recentPaymentsCache = (revision, [:]) }
        recentPaymentsCache?.values[filter] = value
        return value
    }

    /// Due before payday: the next unpaid bills in this cycle, soonest first. Four,
    /// so the two-column grid ends on a full row; Plan has the rest.
    var billsDueBeforePayday: [Bill] {
        Array(bills.filter { !$0.isPaid && $0.dueDate < plan.end }.sorted { $0.dueDate < $1.dueDate }.prefix(4))
    }
}
