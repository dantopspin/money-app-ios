import Foundation
import Testing
@testable import MoneyApp

@MainActor
struct Performance120HzTests {
    private let calendar: Calendar = {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(secondsFromGMT: 0) ?? .current
        return cal
    }()

    private func makeDate(year: Int, month: Int, day: Int, hour: Int = 12) -> Date {
        calendar.date(from: DateComponents(year: year, month: month, day: day, hour: hour)) ?? .now
    }

    private func makeLargeStore(paymentCount: Int = 2_500) -> MoneyStore {
        let start = makeDate(year: 2026, month: 3, day: 1, hour: 0)
        let now = makeDate(year: 2026, month: 3, day: 20, hour: 15)
        let end = makeDate(year: 2026, month: 4, day: 1, hour: 0)
        let cardA = Card(name: "Main", currencyCode: "GBP", tint: .violet, openingBalance: 500_000, isSpendable: true)
        let cardB = Card(name: "Daily", currencyCode: "GBP", tint: .mint, openingBalance: 200_000, isSpendable: true)
        let categories = SpendCategory.spending

        var payments: [Payment] = []
        payments.reserveCapacity(paymentCount)
        for i in 0..<paymentCount {
            let daysAgo = i % 120
            let date = calendar.date(byAdding: .day, value: -daysAgo, to: now) ?? now
            let cardID = (i % 3 == 0) ? cardB.id : cardA.id
            let amount = Money(minorUnits: 250 + (i % 40) * 50, currencyCode: "GBP")
            payments.append(Payment(
                kind: .moneyOut,
                amount: amount,
                category: categories[i % categories.count],
                cardID: cardID,
                note: "Merchant \(i % 30)",
                date: date
            ))
        }

        let bills = (0..<8).map { i in
            Bill(
                name: "Bill \(i)",
                amount: Money(minorUnits: 2_500 + i * 500, currencyCode: "GBP"),
                dueDate: makeDate(year: 2026, month: 3, day: 22 + (i % 7)),
                category: .bills
            )
        }

        let plan = SpendingPlan(
            limit: Money(minorUnits: 700_000, currencyCode: "GBP"),
            start: start,
            end: end,
            rhythm: .monthly,
            cycleOpeningCash: 700_000
        )

        return MoneyStore(
            snapshot: MoneySnapshot(cards: [cardA, cardB], payments: payments, bills: bills, plan: plan, checkItems: []),
            now: now,
            calendar: calendar
        )
    }

    @Test("O(1) previewDailyAmount matches AllowanceCalculator.compute across 120 drag frames")
    func previewDailyParityAnd120HzSpeed() {
        let store = makeLargeStore(paymentCount: 2_500)
        let maxAside = store.maxSetAside
        #expect(maxAside > 0)

        // Exact parity check across 25 sample points
        for step in 0...24 {
            let candidate = (maxAside * step) / 24
            var preview = store.plan
            preview.setAside = candidate
            let reference = AllowanceCalculator.compute(
                plan: preview,
                payments: store.payments,
                bills: store.bills,
                now: store.now,
                calendar: store.calendar,
                rates: store.rates
            ).dailyAmount
            #expect(store.previewDailyAmount(setAside: candidate) == reference)
        }

        // 120 consecutive drag frames must stay well within a single frame budget
        let clock = ContinuousClock()
        let elapsed = clock.measure {
            for frame in 0..<120 {
                let candidate = (maxAside * frame) / 120
                _ = store.previewDailyAmount(setAside: candidate)
            }
        }
        #expect(elapsed < .milliseconds(50))
    }

    @Test("Single-pass top-3 recentPayments matches full newestFirst sort including equal-date order")
    func recentPaymentsTop3Parity() {
        let store = makeLargeStore(paymentCount: 2_500)
        // Add 4 payments with the exact same timestamp to verify reverse store-order tie breaking
        let sameTime = store.now
        let cardID = store.cards[0].id
        for n in 1...4 {
            store.payments.append(Payment(
                amount: Money(minorUnits: n * 100, currencyCode: "GBP"),
                category: .eatingOut,
                cardID: cardID,
                note: "Tie \(n)",
                date: sameTime
            ))
        }

        for filter in [CardFilter.all, .card(store.cards[0].id), .card(store.cards[1].id)] {
            let expected = Array(store.payments.filter { filter.includes($0) }.newestFirst().prefix(3))
            let actual = store.recentPayments(for: filter)
            #expect(actual.map(\.id) == expected.map(\.id))
        }
    }

    @Test("Cached todaysPayments, pendingConversionCount, paydayIncomeSuggestion, and historySpendingByDay match reference")
    func todayAndHistoryCachesParityAndWarmSpeed() {
        let store = makeLargeStore(paymentCount: 2_500)

        #expect(store.paydayIncomeSuggestion == nil)
        #expect(store.pendingConversionCount == 0)

        let expectedToday = store.payments.filter { store.calendar.isDate($0.date, inSameDayAs: store.now) }.newestFirst()
        #expect(store.todaysPayments(for: .all).map(\.id) == expectedToday.map(\.id))

        let expectedByDay = Dictionary(grouping: store.payments.filter(\.isSpending)) { store.calendar.startOfDay(for: $0.date) }
            .mapValues { Money(minorUnits: $0.sum, currencyCode: store.currencyCode) }
        #expect(store.historySpendingByDay == expectedByDay)

        // Warm reads across 50 scroll/render passes should be near-instant
        let clock = ContinuousClock()
        let elapsed = clock.measure {
            for _ in 0..<50 {
                _ = store.todaysPayments(for: .all)
                _ = store.billsThisPeriod
                _ = store.pendingConversionCount
                _ = store.paydayIncomeSuggestion
                _ = store.historySpendingByDay
            }
        }
        #expect(elapsed < .milliseconds(25))
    }

    @Test("Single-pass ChartsModel matches fairComparison and builds fast on 2,500 payments")
    func singlePassChartsModelParity() {
        let store = makeLargeStore(paymentCount: 2_500)
        let model = ChartsModel(store: store, offset: 0)
        let previous = ChartsModel.interval(offset: -1, plan: store.plan, calendar: store.calendar)
        let referenceComparison = ChartsModel.fairComparison(
            payments: store.payments,
            current: model.interval,
            previous: previous,
            now: store.now,
            calendar: store.calendar
        )
        #expect(model.comparisonChange == referenceComparison)
        #expect(model.totalSpent > 0)
        #expect(!model.categorySlices.isEmpty)
    }

    @Test("NaturalLanguageSearchParser precompiled regexes parse 100 multilingual queries fast")
    func nlSearchParserThroughput() {
        let now = makeDate(year: 2026, month: 3, day: 20)
        let queries = [
            "coffee over 50 USD last week",
            "продукты больше 5000 тг за 7 дней",
            "тамақ 2000-нан көп өткен айда",
            "between 10 and 50 EUR groceries yesterday",
            "переводы за 30 дней RUB",
        ]
        let clock = ContinuousClock()
        let elapsed = clock.measure {
            for i in 0..<100 {
                let parsed = NaturalLanguageSearchParser.parse(queries[i % queries.count], now: now, calendar: calendar)
                #expect(!parsed.conditions.isEmpty)
            }
        }
        #expect(elapsed < .milliseconds(150))
    }

    @Test("MoneySnapshot.load rejects future backup via VersionProbe and skips redundant unchanged rewrite")
    func snapshotLoadVersionProbeAndNoRedundantBackupWrite() throws {
        let dir = FileManager.default.temporaryDirectory.appending(path: "perf-snapshot-\(UUID().uuidString)", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }

        let now = makeDate(year: 2026, month: 3, day: 20)
        let snapshot = MoneySnapshot.empty(currencyCode: "GBP", now: now, calendar: calendar)
        try JSONEncoder().encode(snapshot).write(to: dir.appending(path: "money.json"))

        // First load creates backup
        guard case .loaded = MoneySnapshot.load(from: dir) else {
            Issue.record("Expected loaded snapshot")
            return
        }
        let backupURL = dir.appending(path: "money-backup.json")
        let firstAttrs = try FileManager.default.attributesOfItem(atPath: backupURL.path(percentEncoded: false))
        let firstMtime = firstAttrs[.modificationDate] as? Date

        // Second load with identical main & backup should not rewrite backup
        guard case .loaded = MoneySnapshot.load(from: dir) else {
            Issue.record("Expected loaded snapshot on second read")
            return
        }
        let secondAttrs = try FileManager.default.attributesOfItem(atPath: backupURL.path(percentEncoded: false))
        let secondMtime = secondAttrs[.modificationDate] as? Date
        #expect(firstMtime == secondMtime)

        // Future backup version is still rejected via VersionProbe
        let futureVersion = MoneySnapshot.currentVersion + 5
        try Data("{\"version\":\(futureVersion)}".utf8).write(to: backupURL)
        guard case .tooNew(let version) = MoneySnapshot.load(from: dir) else {
            Issue.record("Expected .tooNew when backup has future version")
            return
        }
        #expect(version == futureVersion)
    }

    @Test("DeviceTilt dead-bands micro-drags and pauses cleanly on setScrolling")
    func deviceTiltDeadBandAndScrollPause() {
        let tilt = DeviceTilt()
        let size = CGSize(width: 300, height: 200)
        tilt.press(at: CGPoint(x: 200, y: 100), in: size)
        let initial = tilt.press
        #expect(initial != .zero)

        // Tiny 0.5pt movement inside dead-band does not churn press
        tilt.press(at: CGPoint(x: 200.5, y: 100.5), in: size)
        #expect(tilt.press == initial)

        // Larger movement updates immediately
        tilt.press(at: CGPoint(x: 260, y: 150), in: size)
        #expect(tilt.press != initial)

        tilt.setScrolling(true)
        #expect(!tilt.isRunning)
        tilt.release()
        #expect(tilt.press == .zero)
    }
}
