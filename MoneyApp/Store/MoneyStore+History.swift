import Foundation

extension MoneyStore {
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

    private var indexedPayments: [IndexedPayment] {
        let (payments, cards) = (self.payments, self.cards)
        if let cached = searchIndexCache, cached.revision == revision { return cached.value }

        var cardNames: [Card.ID: String] = [:]
        for card in cards { cardNames[card.id] = card.name }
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
            let parts = [payment.note, title, payment.amount.decimalValue.description, cardNames[payment.cardID] ?? ""]
            value.append(IndexedPayment(payment: payment, key: Self.folded(parts.joined(separator: "\u{1F}"))))
        }
        searchIndexCache = (revision, value)
        return value
    }

    static func folded(_ text: String) -> String {
        text.folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: .current)
    }

    func daySections(matching search: String, tokens: [HistoryToken] = [], filter: HistoryFilter, range: HistoryDateRange? = nil) -> [DaySection] {
        let query = search.trimmingCharacters(in: .whitespaces)
        let payments = self.payments
        let key = DaySectionsKey(revision: revision, query: query, tokens: tokens, filter: filter, range: range)
        if let cached = daySectionsCache, cached.key == key { return cached.value }

        func passesFilters(_ payment: Payment) -> Bool {
            guard filter.includes(payment), HistoryToken.matches(payment, all: tokens) else { return false }
            return range?.contains(payment.date, calendar: calendar) ?? true
        }

        let matching: [Payment]
        if query.isEmpty {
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

    var historySpendingByDay: [Date: Money] {
        let (payments, calendar, currencyCode) = (self.payments, self.calendar, self.currencyCode)
        if let cached = dayTotalsCache, cached.revision == revision { return cached.value }
        let grouped = Dictionary(grouping: payments.filter(\.isSpending)) { calendar.startOfDay(for: $0.date) }
        let value = grouped.mapValues { Money(minorUnits: $0.sum, currencyCode: currencyCode) }
        dayTotalsCache = (revision, value)
        return value
    }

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
