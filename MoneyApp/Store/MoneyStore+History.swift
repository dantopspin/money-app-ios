import Foundation

extension MoneyStore {
    // MARK: Search and sections

    /// Cached earliest payment date so `HistoryView.body` avoids O(N) scans per redraw.
    var earliestPaymentDate: Date? {
        let payments = self.payments
        if let cached = earliestPaymentCache, cached.revision == revision { return cached.value }
        let value = payments.min { $0.date < $1.date }?.date
        earliestPaymentCache = (revision, value)
        return value
    }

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
        var naturalFilter: NaturalLanguageSearchParser.NaturalSearchFilter? = nil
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
        _ = customCategories
        if let cached = searchIndexCache, cached.revision == revision { return cached.value }

        var cardNames: [Card.ID: String] = [:]
        for card in cards { cardNames[card.id] = card.name }
        // A dozen categories, not ten thousand: look each title up once.
        var categoryTitles: [SpendCategory: String] = [:]
        var amountTitles: [Money: String] = [:]

        var value: [IndexedPayment] = []
        value.reserveCapacity(payments.count)
        for payment in payments {
            let title: String
            if let known = categoryTitles[payment.category] {
                title = known
            } else {
                title = categoryName(payment.category)
                categoryTitles[payment.category] = title
            }
            let amountTitle: String
            if let known = amountTitles[payment.amount] {
                amountTitle = known
            } else {
                amountTitle = payment.amount.decimalValue.description
                amountTitles[payment.amount] = amountTitle
            }
            // A separator no one can type, so a match can't span two fields.
            let source = cardNames[payment.cardID] ?? ""
            // Transfers remain findable by either card.
            let destination = payment.destinationCardID.flatMap { cardNames[$0] } ?? ""
            let key = "\(payment.note)\u{1F}\(title)\u{1F}\(amountTitle)\u{1F}\(source)\u{1F}\(destination)"
            value.append(IndexedPayment(payment: payment, key: Self.folded(key)))
        }
        searchIndexCache = (revision, value)
        return value
    }

    /// Case, accents and width set aside, as `localizedStandardContains` does,
    /// but once per payment instead of once per comparison.
    static func folded(_ text: String) -> String {
        text.folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: .current)
    }

    /// History grouped by day, newest first, filtered by search text, tokens, kind, and optional natural-language conditions.
    func daySections(
        matching search: String,
        tokens: [HistoryToken] = [],
        filter: HistoryFilter,
        range: HistoryDateRange? = nil,
        naturalFilter: NaturalLanguageSearchParser.NaturalSearchFilter? = nil
    ) -> [DaySection] {
        let query = search.trimmingCharacters(in: .whitespaces)
        let payments = self.payments
        _ = (cards, customCategories, calendar, plan)
        let key = DaySectionsKey(revision: revision, query: query, tokens: tokens, filter: filter, range: range, naturalFilter: naturalFilter)
        // The body runs this again on every pass, with the same arguments.
        if let cached = daySectionsCache, cached.key == key { return cached.value }

        // Compile the token sets and calendar bounds once, not once per payment.
        var categories: Set<SpendCategory> = naturalFilter?.categories ?? []
        var cardIDs: Set<Card.ID> = []
        for token in tokens {
            switch token {
            case .category(let category): categories.insert(category)
            case .card(let id, _): cardIDs.insert(id)
            }
        }
        let effectiveFilter = filter != .all ? filter : (naturalFilter?.kind ?? .all)
        let effectiveRange = range ?? naturalFilter?.range
        let effectiveCurrency = naturalFilter?.currencyCode
        let effectiveAmount = naturalFilter?.amountCondition

        let calendar = self.calendar
        let bounds = effectiveRange.map {
            calendar.startOfDay(for: min($0.start, $0.end))...calendar.startOfDay(for: max($0.start, $0.end))
        }
        let unrestricted = effectiveFilter == .all && categories.isEmpty && cardIDs.isEmpty && effectiveCurrency == nil && effectiveAmount == nil
        let currency = currencyCode

        func passesFilters(_ payment: Payment) -> Bool {
            unrestricted || (effectiveFilter.includes(payment)
                && (categories.isEmpty || categories.contains(payment.category))
                && (cardIDs.isEmpty || cardIDs.contains(payment.cardID)
                    || (payment.kind == .move && payment.destinationCardID.map { cardIDs.contains($0) } == true))
                && (effectiveCurrency == nil || payment.amount.currencyCode == effectiveCurrency)
                && (effectiveAmount == nil || effectiveAmount?.matches(payment.amount) == true))
        }

        // Keep store order within each bucket. Calendar day intervals handle DST
        // and non-Gregorian calendars; sequential dates reuse the last interval.
        var grouped: [Date: [Payment]] = [:]
        var lastDay: DateInterval?
        func append(_ payment: Payment) {
            let day: Date
            if let lastDay, payment.date >= lastDay.start, payment.date < lastDay.end {
                day = lastDay.start
            } else if let interval = calendar.dateInterval(of: .day, for: payment.date) {
                lastDay = interval
                day = interval.start
            } else {
                day = calendar.startOfDay(for: payment.date)
                lastDay = nil
            }
            guard bounds?.contains(day) ?? true else { return }
            grouped[day, default: []].append(payment)
        }
        if query.isEmpty {
            for payment in payments where passesFilters(payment) { append(payment) }
        } else {
            let folded = Self.folded(query)
            for item in indexedPayments where item.key.contains(folded) && passesFilters(item.payment) {
                append(item.payment)
            }
        }

        let sections = grouped.keys.sorted(by: >).map { day in
            let bucket = grouped[day] ?? []
            // Most buckets are already chronological. Reverse that order to
            // preserve newest-first and reverse store order for equal dates.
            let ascending = zip(bucket, bucket.dropFirst()).allSatisfy { $0.0.date <= $0.1.date }
            let items = ascending ? Array(bucket.reversed()) : bucket.newestFirst()
            let out = items.filter(\.isSpending).sum
            return DaySection(day: day, payments: items, totalOut: Money(minorUnits: out, currencyCode: currency))
        }
        daySectionsCache = (key, sections)
        return sections
    }

    /// Cached day totals keep the calendar strip independent of search and scroll state.
    var historySpendingByDay: [Date: Money] {
        let (payments, calendar, currencyCode) = (self.payments, self.calendar, self.currencyCode)
        if let cached = dayTotalsCache, cached.revision == revision { return cached.value }
        var sums: [Date: Int] = [:]
        var lastDay: DateInterval?
        for payment in payments where payment.isSpending {
            let dayStart: Date
            if let cached = lastDay, payment.date >= cached.start && payment.date < cached.end {
                dayStart = cached.start
            } else {
                dayStart = calendar.startOfDay(for: payment.date)
                if let nextDay = calendar.date(byAdding: .day, value: 1, to: dayStart) {
                    lastDay = DateInterval(start: dayStart, end: nextDay)
                }
            }
            sums[dayStart, default: 0] = sums[dayStart, default: 0].addingClamped(payment.planAmount.minorUnits)
        }
        let value = sums.mapValues { Money(minorUnits: $0, currencyCode: currencyCode) }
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
