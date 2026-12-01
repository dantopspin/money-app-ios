import Foundation

extension MoneyStore {
    // MARK: Search and sections

    /// A payment with everything History searches folded into one string: the
    /// note, what it was for, the amount as it was typed, and the card's name.
    struct IndexedPayment {
        let payment: Payment
        let key: String
    }

    struct DaySectionsKey: Equatable {
        var revision: Int
        var query: String
        var tokens: [HistoryToken]
        var filter: HistoryFilter
        var range: HistoryDateRange?
    }

    /// The search index, rebuilt when the data changes rather than when someone
    /// types — and only ever asked for while a search is running, because folding
    /// ten thousand strings is not worth doing for a screen nobody searched.
    ///
    /// Searching used to redo all of this per payment per character: a
    /// localisation lookup for the category, a `Decimal` turned into a string, a
    /// linear scan of the cards, and four locale-aware comparisons. At ten
    /// thousand payments that was 224 ms a keystroke, against an 8 ms frame.
    private var indexedPayments: [IndexedPayment] {
        // Read the inputs before the cache hit, so Observation still tracks them.
        let (payments, cards) = (self.payments, self.cards)
        if let cached = searchIndexCache, cached.revision == revision { return cached.value }

        var cardNames: [Card.ID: String] = [:]
        for card in cards { cardNames[card.id] = card.name }
        // A dozen categories, not ten thousand: look each title up once.
        var categoryTitles: [SpendCategory: String] = [:]

        var value: [IndexedPayment] = []
        value.reserveCapacity(payments.count)
        for payment in payments {
            let title: String
            if let known = categoryTitles[payment.category] {
                title = known
            } else {
                title = String(localized: payment.category.title)
                categoryTitles[payment.category] = title
            }
            // A separator no one can type, so a match can't span two fields.
            let parts = [
                payment.note,
                title,
                payment.amount.decimalValue.description,
                cardNames[payment.cardID] ?? "",
                // A transfer is findable by the card it went to, not just the
                // one it left. This was a fifth comparison per payment per
                // keystroke on the scan the index replaced.
                payment.destinationCardID.flatMap { cardNames[$0] } ?? "",
            ]
            value.append(IndexedPayment(payment: payment, key: Self.folded(parts.joined(separator: "\u{1F}"))))
        }
        searchIndexCache = (revision, value)
        return value
    }

    /// Case, accents and width set aside, as `localizedStandardContains` does,
    /// but once per payment instead of once per comparison.
    static func folded(_ text: String) -> String {
        text.folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: .current)
    }

    /// History grouped by day, newest first, filtered by search text and kind.
    func daySections(matching search: String, tokens: [HistoryToken] = [], filter: HistoryFilter, range: HistoryDateRange? = nil) -> [DaySection] {
        let query = search.trimmingCharacters(in: .whitespaces)
        let payments = self.payments
        let key = DaySectionsKey(revision: revision, query: query, tokens: tokens, filter: filter, range: range)
        // The body runs this again on every pass, with the same arguments.
        if let cached = daySectionsCache, cached.key == key { return cached.value }

        func passesFilters(_ payment: Payment) -> Bool {
            guard filter.includes(payment), HistoryToken.matches(payment, all: tokens) else { return false }
            return range?.contains(payment.date, calendar: calendar) ?? true
        }

        let matching: [Payment]
        if query.isEmpty {
            // Nothing is being searched, so the search index isn't needed. Building
            // it here charged every saved payment for a search nobody ran: it took
            // the first draw after a change from 42 ms to 142 ms.
            matching = payments.filter(passesFilters)
        } else {
            let folded = Self.folded(query)
            matching = indexedPayments.compactMap { item in
                guard passesFilters(item.payment) else { return nil }
                return item.key.contains(folded) ? item.payment : nil
            }
        }
        let grouped = Dictionary(grouping: matching) { calendar.startOfDay(for: $0.date) }
        let sections = grouped.keys.sorted(by: >).map { day in
            let items = (grouped[day] ?? []).sorted { $0.date > $1.date }
            let out = items.filter(\.isSpending).sum
            return DaySection(day: day, payments: items, totalOut: Money(minorUnits: out, currencyCode: currencyCode))
        }
        daySectionsCache = (key, sections)
        return sections
    }

    /// Cached day totals keep the calendar strip independent of search and scroll state.
    var historySpendingByDay: [Date: Money] {
        let (payments, calendar, currencyCode) = (self.payments, self.calendar, self.currencyCode)
        if let cached = dayTotalsCache, cached.revision == revision { return cached.value }
        let grouped = Dictionary(grouping: payments.filter(\.isSpending)) { calendar.startOfDay(for: $0.date) }
        let value = grouped.mapValues { Money(minorUnits: $0.sum, currencyCode: currencyCode) }
        dayTotalsCache = (revision, value)
        return value
    }

    /// Shown as soon as History's search opens: the most-used categories this
    /// period, then each card when there's more than one. Often the search ends here.
    func suggestedHistoryTokens(excluding chosen: [HistoryToken]) -> [HistoryToken] {
        let (payments, plan, cards) = (self.payments, self.plan, self.cards)
        if let cached = suggestionsCache, cached.revision == revision, cached.chosen == chosen {
            return cached.value
        }
        let counts = Dictionary(grouping: payments.filter { plan.contains($0.date) && $0.isSpending }, by: \.category)
            .mapValues(\.count)
        let categories = counts.sorted { $0.value > $1.value }.prefix(4).map { HistoryToken.category($0.key) }
        let cardTokens = cards.count > 1 ? cards.map { HistoryToken.card($0.id, name: $0.name) } : []
        let value = (categories + cardTokens).filter { !chosen.contains($0) }
        suggestionsCache = (revision, chosen, value)
        return value
    }
}
