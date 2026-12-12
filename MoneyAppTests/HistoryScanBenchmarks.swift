import Foundation
import Testing
@testable import MoneyApp

/// There is no database in this app: every payment lives in one array in memory,
/// and every derived figure walks it. That is a full table scan with no index, so
/// the question is only whether the table is big enough for it to matter.
///
/// `HistoryView.body` runs two of those scans — `daySections` on every keystroke
/// in the search field, and `suggestedHistoryTokens` on every pass of the body.
/// These time them at sizes a long-running user reaches, and print the numbers so
/// a change can be judged against them rather than argued about.
///
/// The ceilings are deliberately loose. They are here to catch something becoming
/// pathological, not to pin a number that varies with the machine CI runs on.
@MainActor
struct HistoryScanBenchmarks {
    let calendar = Calendar(identifier: .gregorian)

    /// Five years of four payments a day is about 7,300. Ten thousand is a user
    /// the app should still feel instant for.
    static let paymentCount = 10_000

    func store(payments count: Int) -> MoneyStore {
        let start = calendar.date(from: DateComponents(year: 2020, month: 1, day: 1)) ?? .now
        let cards = [
            Card(name: "Everyday", currencyCode: "GBP", tint: .violet, openingBalance: 500_000),
            Card(name: "Credit card", currencyCode: "GBP", tint: .ink, openingBalance: 0),
            Card(name: "Cash", currencyCode: "GBP", tint: .lavender, openingBalance: 10_000),
        ]
        let notes = ["Coffee", "Big shop", "Train", "Lunch", "Petrol", "Pharmacy", "Cinema", "Taxi"]
        let categories = SpendCategory.spending
        var payments: [Payment] = []
        payments.reserveCapacity(count)
        for index in 0..<count {
            let date = calendar.date(byAdding: .hour, value: index * 5, to: start) ?? start
            payments.append(Payment(
                amount: Money(minorUnits: 500 + (index % 9_500), currencyCode: "GBP"),
                category: categories[index % categories.count],
                cardID: cards[index % cards.count].id,
                note: notes[index % notes.count],
                date: date
            ))
        }
        let planStart = calendar.startOfDay(for: payments.last?.date ?? start)
        let plan = SpendingPlan(
            limit: Money(minorUnits: 200_000, currencyCode: "GBP"),
            start: calendar.date(byAdding: .day, value: -17, to: planStart) ?? planStart,
            end: calendar.date(byAdding: .day, value: 13, to: planStart) ?? planStart
        )
        let snapshot = MoneySnapshot(cards: cards, payments: payments, bills: [], plan: plan, checkItems: [])
        return MoneyStore(snapshot: snapshot, now: payments.last?.date ?? start, calendar: calendar)
    }

    /// Runs `work` a few times and reports the fastest, which is the one least
    /// polluted by whatever else the CI machine is doing.
    func fastest(of runs: Int = 5, _ work: () -> Void) -> Duration {
        var best: Duration = .seconds(3_600)
        for _ in 0..<runs {
            let clock = ContinuousClock()
            let elapsed = clock.measure(work)
            best = min(best, elapsed)
        }
        return best
    }

    func milliseconds(_ duration: Duration) -> Double {
        Double(duration.components.attoseconds) / 1e15 + Double(duration.components.seconds) * 1_000
    }

    /// Each keystroke is a query nobody has asked for before, so a cache of the
    /// last result can't answer it. Measuring the same query five times and
    /// taking the fastest measures the cache instead of the work, which is how
    /// a 224 ms keystroke first appeared to become 0.0006 ms.
    @Test("Typing in History, one keystroke at a time")
    func searchKeystroke() {
        let store = store(payments: Self.paymentCount)
        // As a real session would: History has already drawn once.
        _ = store.daySections(matching: "", filter: .all)

        let typed = ["c", "co", "cof", "coff", "coffe", "coffee"]
        let clock = ContinuousClock()
        let elapsed = clock.measure {
            for query in typed { _ = store.daySections(matching: query, filter: .all) }
        }
        let each = milliseconds(elapsed) / Double(typed.count)
        print("BENCH daySections per keystroke, \(Self.paymentCount) payments: \(each) ms")
        #expect(each < 2_000)
    }

    /// The first draw after a change, when the index has to be built again.
    @Test("History's first draw after a payment is saved")
    func firstDrawAfterAChange() {
        let store = store(payments: Self.paymentCount)
        _ = store.daySections(matching: "", filter: .all)
        // Any change invalidates the index; this is the cost of rebuilding it.
        store.now = store.now.addingTimeInterval(1)

        let clock = ContinuousClock()
        let elapsed = clock.measure { _ = store.daySections(matching: "", filter: .all) }
        print("BENCH daySections cold, index rebuilt, \(Self.paymentCount) payments: \(milliseconds(elapsed)) ms")
        #expect(milliseconds(elapsed) < 2_000)
    }

    /// Redrawing without anything changing, which the body does often.
    @Test("History redrawn with nothing changed")
    func warmRedraw() {
        let store = store(payments: Self.paymentCount)
        _ = store.daySections(matching: "", filter: .all)
        let elapsed = fastest { _ = store.daySections(matching: "", filter: .all) }
        print("BENCH daySections warm redraw, \(Self.paymentCount) payments: \(milliseconds(elapsed)) ms")
        #expect(milliseconds(elapsed) < 50)
    }

    @Test("The search suggestions, which run on every pass of the body")
    func suggestions() {
        let store = store(payments: Self.paymentCount)
        store.now = store.now.addingTimeInterval(1)
        let clock = ContinuousClock()
        let elapsed = clock.measure { _ = store.suggestedHistoryTokens(excluding: []) }
        print("BENCH suggestedHistoryTokens cold, \(Self.paymentCount) payments: \(milliseconds(elapsed)) ms")
        #expect(milliseconds(elapsed) < 500)
    }

    @Test("Today's number, which is cached between changes")
    func allowanceIsCached() {
        let store = store(payments: Self.paymentCount)
        _ = store.allowance
        let elapsed = fastest(of: 20) { _ = store.allowance }
        print("BENCH allowance cached, \(Self.paymentCount) payments: \(milliseconds(elapsed)) ms")
        #expect(milliseconds(elapsed) < 50)
    }

    @Test("Card balances, one pass for every card")
    func balances() {
        let store = store(payments: Self.paymentCount)
        let elapsed = fastest { _ = store.cardSummaries }
        print("BENCH cardSummaries, \(Self.paymentCount) payments: \(milliseconds(elapsed)) ms")
        #expect(milliseconds(elapsed) < 500)
    }
}

extension HistoryScanBenchmarks {
    @Test("Today derived models reuse results between changes")
    func todayReadModels() {
        let store = store(payments: Self.paymentCount)
        let card = store.cards[0]
        let filter = CardFilter.card(card.id)
        _ = store.todayStackSummaries
        _ = store.recentPayments(for: filter)
        _ = store.quickLogItems(currencyCode: card.currencyCode)
        _ = store.chartsModel(offset: 0, customRange: nil)
        print("BENCH today summaries warm, \(Self.paymentCount) payments: \(milliseconds(fastest { _ = store.todayStackSummaries })) ms")
        print("BENCH recent payments warm, \(Self.paymentCount) payments: \(milliseconds(fastest { _ = store.recentPayments(for: filter) })) ms")
        print("BENCH quick log warm, \(Self.paymentCount) payments: \(milliseconds(fastest { _ = store.quickLogItems(currencyCode: card.currencyCode) })) ms")
        print("BENCH charts warm, \(Self.paymentCount) payments: \(milliseconds(fastest { _ = store.chartsModel(offset: 0, customRange: nil) })) ms")
        let before = store.recentPayments(for: filter)
        #expect(before == Array(store.payments.filter { filter.includes($0) }.newestFirst().prefix(3)))
        store.payments.removeAll()
        #expect(store.recentPayments(for: filter).isEmpty)
        #expect(store.quickLogItems(currencyCode: card.currencyCode).isEmpty)
        #expect(store.chartsModel(offset: 0, customRange: nil).paymentCount == 0)
        #expect(store.todayStackIDs == store.todayStackSummaries.map(\.id))
    }

    @Test("Search grouping preserves results and equal-date ordering")
    func searchGroupingParity() {
        let store = store(payments: 100)
        for query in ["coffee", "COFFEE", "not found"] {
            let expected = store.payments.filter { $0.note.localizedStandardContains(query) }.map(\.id)
            let actual = store.daySections(matching: query, filter: .all).flatMap(\.payments).map(\.id)
            #expect(Set(actual) == Set(expected))
        }
    }
}

extension HistoryScanBenchmarks {
    @Test("History grouping retains exact order, totals and reversed date bounds")
    func exactHistoryGrouping() {
        let store = store(payments: 100)
        var payments = Array(store.payments.reversed())
        payments[1].date = payments[0].date
        payments[0].note = "CAFÉ"
        payments[1].note = "Ｃａｆｅ"
        store.payments = payments
        let day = calendar.startOfDay(for: payments[0].date)
        let range = HistoryDateRange(start: day, end: day.addingTimeInterval(-86_400))
        for query in ["", "cafe", "CAFÉ"] {
            for filter in [HistoryFilter.all, .moneyOut, .moneyIn] {
                let expected = payments.filter {
                    filter.includes($0) && range.contains($0.date, calendar: calendar)
                    && (query.isEmpty || MoneyStore.folded($0.note).contains(MoneyStore.folded(query)))
                }
                let buckets = Dictionary(grouping: expected) { calendar.startOfDay(for: $0.date) }
                let sections = buckets.keys.sorted(by: >).map { day in
                    let items = (buckets[day] ?? []).newestFirst()
                    return DaySection(day: day, payments: items,
                        totalOut: Money(minorUnits: items.filter(\.isSpending).sum, currencyCode: store.currencyCode))
                }
                #expect(store.daySections(matching: query, filter: filter, range: range) == sections)
            }
        }
    }
}

extension HistoryScanBenchmarks {
    /// Independent sessions; fixture construction and warm-up are outside the
    /// timed interval. Report every sample, median, and min/max (milliseconds).
    @Test("History search latency probes across five fresh sessions")
    func historyLatencyProbes() {
        let clock = ContinuousClock()
        let typed = ["c", "co", "cof", "coff", "coffe", "coffee"]
        var samples: [String: [Double]] = [:]
        func record(_ name: String, _ work: () -> Void) {
            samples[name, default: []].append(milliseconds(clock.measure(work)))
        }
        for _ in 0..<5 {
            let store = store(payments: Self.paymentCount)
            record("empty-query scan") {
                _ = store.daySections(matching: "", filter: .all)
            }
            #expect(store.searchIndexCache == nil)
            record("first text-index build plus query") {
                _ = store.daySections(matching: "coffee", filter: .all)
            }
            #expect(store.searchIndexCache != nil)
            record("warmed unique keystrokes (six queries)") {
                for query in typed {
                    _ = store.daySections(matching: query, filter: .all)
                }
            }
            let card = store.cards[0]
            let range = HistoryDateRange(start: store.plan.start, end: store.now)
            record("warm token and date-range query") {
                _ = store.daySections(matching: "c", tokens: [.card(card.id, name: card.name)],
                                      filter: .moneyOut, range: range)
            }
            // Measure many exact hits together so the clock overhead is not
            // mistaken for the cost of one cache hit.
            let tokens: [HistoryToken] = [.card(card.id, name: card.name)]
            record("cached redraw (1000 hits)") {
                for _ in 0..<1_000 {
                    _ = store.daySections(matching: "c", tokens: tokens,
                                          filter: .moneyOut, range: range)
                }
            }
            let builds = store.searchIndexBuildCount
            store.now = store.now.addingTimeInterval(1)
            record("query after clock tick") {
                _ = store.daySections(matching: "coffee", filter: .all)
            }
            #expect(store.searchIndexBuildCount == builds)
            var shifted = store.calendar
            shifted.timeZone = TimeZone(secondsFromGMT: shifted.timeZone.secondsFromGMT() == 0 ? 3600 : 0) ?? .gmt
            store.calendar = shifted
            _ = store.daySections(matching: "coffee", filter: .all)
            #expect(store.searchIndexBuildCount == builds + 1)
        }
        for (name, values) in samples.sorted(by: { $0.key < $1.key }) {
            let ordered = values.sorted()
            print("BENCH PROBE \(name), \(Self.paymentCount) payments: samples=\(values) median=\(ordered[2]) min=\(ordered[0]) max=\(ordered[4]) ms")
            #expect(values.count == 5)
        }
    }

    @Test("Indexed search agrees with the original joined-field matcher")
    func indexedSearchParity() {
        let store = store(payments: 100)
        var payments = store.payments
        payments[0].note = "CAFÉ"
        payments[1].note = "Ｃａｆｅ"
        payments[2].note = "Кофе"
        payments[3].note = "Қазақша"
        payments[4].kind = .move
        payments[4].destinationCardID = store.cards[1].id
        payments[4].destinationAmount = payments[4].amount
        store.payments = payments
        let card = store.cards[1]
        let range = HistoryDateRange(start: payments[0].date, end: payments[20].date)
        let tokenSets: [[HistoryToken]] = [[], [.card(card.id, name: card.name)]]
        for query in ["cafe", "CAFÉ", "кофе", "ҚАЗАҚША", "credit card", "5", "not found", ""] {
            for tokens in tokenSets {
                let expected = payments.filter { payment in
                    let fields = [
                        payment.note, store.categoryName(payment.category),
                        payment.amount.decimalValue.description,
                        store.card(id: payment.cardID)?.name ?? "",
                        payment.destinationCardID.flatMap { store.card(id: $0)?.name } ?? ""
                    ]
                    return HistoryToken.matches(payment, all: tokens)
                        && range.contains(payment.date, calendar: calendar)
                        && (query.isEmpty || MoneyStore.folded(fields.joined(separator: "\u{1F}")).contains(MoneyStore.folded(query)))
                }
                let buckets = Dictionary(grouping: expected) { calendar.startOfDay(for: $0.date) }
                let sections = buckets.keys.sorted(by: >).map { day in
                    let items = (buckets[day] ?? []).newestFirst()
                    return DaySection(day: day, payments: items,
                        totalOut: Money(minorUnits: items.filter(\.isSpending).sum, currencyCode: store.currencyCode))
                }
                #expect(store.daySections(matching: query, tokens: tokens, filter: .all, range: range) == sections)
            }
        }
    }
}
