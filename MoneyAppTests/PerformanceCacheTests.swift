import Foundation
import Testing
@testable import MoneyApp

@MainActor
@Suite("Performance Batches 1–4: Parity, Cache Coherence & Latency Benchmarks")
struct PerformanceCacheTests {
    private var fixedCalendar: Calendar {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(secondsFromGMT: 0)!
        return cal
    }

    private func makeFixture(paymentCount: Int) -> (store: MoneyStore, mainCard: Card, savingsCard: Card, goal: SavingsGoal, subBill: Bill) {
        let cal = fixedCalendar
        let now = Date(timeIntervalSince1970: 1_736_942_400) // 2025-01-15 12:00 UTC
        let start = cal.date(byAdding: .day, value: -14, to: cal.startOfDay(for: now))!
        let end = cal.date(byAdding: .day, value: 16, to: cal.startOfDay(for: now))!

        let mainCard = Card(name: "Main Checking", currencyCode: "USD", tint: .violet, openingBalance: 500_000, isSpendable: true)
        let savingsCard = Card(name: "Emergency Pot", currencyCode: "USD", tint: .mint, openingBalance: 120_000, isSpendable: false)
        let foreignCard = Card(name: "Travel EUR", currencyCode: "EUR", tint: .ocean, openingBalance: 40_000, isSpendable: true)

        let seriesID = UUID()
        var paidLastMonth = Bill(
            name: "Cloud Storage",
            amount: Money(minorUnits: 999, currencyCode: "USD"),
            dueDate: cal.date(byAdding: .month, value: -1, to: now)!,
            repeats: .monthly,
            paidOn: cal.date(byAdding: .month, value: -1, to: now)!
        )
        paidLastMonth.seriesID = seriesID
        paidLastMonth.isSubscription = true
        paidLastMonth.subscriptionLineageID = seriesID

        var upcomingSub = Bill(
            name: "Cloud Storage",
            amount: Money(minorUnits: 1_299, currencyCode: "USD"),
            dueDate: cal.date(byAdding: .day, value: 5, to: cal.startOfDay(for: now))!,
            repeats: .monthly
        )
        upcomingSub.seriesID = seriesID
        upcomingSub.isSubscription = true
        upcomingSub.subscriptionLineageID = seriesID
        let rentBill = Bill(
            name: "Rent",
            amount: Money(minorUnits: 120_000, currencyCode: "USD"),
            dueDate: cal.date(byAdding: .day, value: 10, to: cal.startOfDay(for: now))!,
            repeats: .monthly
        )

        let goal = SavingsGoal(
            cardID: savingsCard.id,
            name: "Emergency Fund",
            target: Money(minorUnits: 300_000, currencyCode: "USD"),
            deadline: cal.date(byAdding: .month, value: 6, to: now)!
        )

        let categories: [SpendCategory] = [.groceries, .eatingOut, .transport, .shopping, .bills, .other]
        var payments: [Payment] = []
        payments.reserveCapacity(paymentCount)
        for i in 0..<paymentCount {
            let daysAgo = i % 85
            let date = cal.date(byAdding: .day, value: -daysAgo, to: now)!
            if i % 25 == 0 {
                // Contribution transfer to savings goal
                payments.append(Payment(
                    kind: .move,
                    amount: Money(minorUnits: 5_000, currencyCode: "USD"),
                    category: .other,
                    cardID: mainCard.id,
                    note: "Savings transfer \(i)",
                    date: date,
                    destinationCardID: savingsCard.id,
                    destinationAmount: Money(minorUnits: 5_000, currencyCode: "USD")
                ))
            } else if i % 40 == 0 {
                payments.append(Payment(
                    kind: .moneyIn,
                    amount: Money(minorUnits: 80_000, currencyCode: "USD"),
                    category: .income,
                    cardID: mainCard.id,
                    note: "Freelance \(i)",
                    date: date
                ))
            } else {
                let cat = categories[i % categories.count]
                let note = i % 17 == 0 ? "Blue Bottle Coffee \(i)" : "Merchant \(i)"
                payments.append(Payment(
                    kind: .moneyOut,
                    amount: Money(minorUnits: 500 + (i % 4_500), currencyCode: "USD"),
                    category: cat,
                    cardID: mainCard.id,
                    note: note,
                    date: date
                ))
            }
        }

        let plan = SpendingPlan(
            limit: Money(minorUnits: 500_000, currencyCode: "USD"),
            start: start,
            end: end,
            rhythm: .monthly,
            cycleOpeningCash: 500_000
        )
        let snapshot = MoneySnapshot(
            cards: [mainCard, savingsCard, foreignCard],
            payments: payments,
            bills: [paidLastMonth, upcomingSub, rentBill],
            plan: plan,
            checkItems: [],
            savingsGoals: [goal]
        )
        let store = MoneyStore(snapshot: snapshot, now: now, calendar: cal)
        store.rates = RateTable(base: "USD", rates: ["EUR": Decimal(string: "0.92")!], updatedAt: now)
        return (store, mainCard, savingsCard, goal, upcomingSub)
    }

    private func measureMs(iterations: Int, _ block: () -> Void) -> (median: Double, p95: Double, max: Double) {
        let clock = ContinuousClock()
        var samples: [Double] = []
        samples.reserveCapacity(iterations)
        for _ in 0..<iterations {
            let elapsed = clock.measure(block)
            let ms = Double(elapsed.components.seconds) * 1_000.0
                + Double(elapsed.components.attoseconds) / 1e15
            samples.append(ms)
        }
        samples.sort()
        let median = samples[samples.count / 2]
        let p95Index = min(samples.count - 1, Int(Double(samples.count - 1) * 0.95))
        return (median, samples[p95Index], samples.last ?? 0)
    }

    // MARK: - 1. 100% Financial Parity Tests

    @Test("Parity: Edit Plan, Recaps, Subscriptions, Goals, Upcoming Bills, and O(1) Card Lookup match uncached computations")
    func financialParityAcrossAllCachedReadModels() {
        let (store, mainCard, savingsCard, goal, _) = makeFixture(paymentCount: 250)
        let cal = store.calendar
        let today = store.startOfToday

        // 1. O(1) Card Lookup parity
        for card in store.cards {
            #expect(store.card(id: card.id) == card)
        }
        #expect(store.card(id: UUID()) == nil)

        // 2. Edit Plan Draft Basis parity
        let nextPayday = cal.date(byAdding: .day, value: 22, to: today)!
        let spendableOverride: [Card.ID: Bool] = [mainCard.id: true]
        let basis = store.planDraftBasis(payday: nextPayday, spendable: spendableOverride)
        let tomorrow = cal.date(byAdding: .day, value: 1, to: today)!
        let expectedCash = CycleRoller.spendableCash(
            at: tomorrow,
            cards: store.cards,
            payments: store.payments,
            currencyCode: store.currencyCode,
            convert: { store.rates?.convert($0, to: store.currencyCode) }
        )
        #expect(basis.previewCash == Money(minorUnits: expectedCash, currencyCode: store.currencyCode))
        // Independent pre-cache reference, including recurring bill materialization.
        var referenceDraft = store.plan
        referenceDraft.end = nextPayday
        referenceDraft.setAside = nil
        let referenceCards = store.cards.map { card in
            var copy = card
            if card.isActive, let value = spendableOverride[card.id], !value || !store.hasLinkedSavingsGoal(cardID: card.id) {
                copy.isSpendable = value
            }
            return copy
        }
        if referenceDraft.cycleOpeningCash != nil {
            referenceDraft.cycleOpeningCash = CycleRoller.spendableCash(
                at: referenceDraft.start, cards: referenceCards, payments: store.payments,
                currencyCode: store.currencyCode, convert: { store.rates?.convert($0, to: store.currencyCode) }
            )
            if let limit = CycleRoller.limit(for: referenceDraft, payments: store.payments, cards: referenceCards) {
                referenceDraft.limit = limit
            }
        }
        let referenceBills = CycleRoller.materialize(store.bills, before: referenceDraft.end, calendar: cal)
        let billed = referenceBills.filter {
            $0.dueDate < referenceDraft.end && (!$0.isPaid || referenceDraft.contains($0.dueDate) || $0.paidOn.map { referenceDraft.contains($0) } == true)
        }.map {
            $0.reservedUnits(in: referenceDraft.currencyCode, rates: store.rates, unresolvedHold: max(0, referenceDraft.spendable))
        }.clampedSum
        let everyday = store.payments.filter {
            referenceDraft.contains($0.date) && $0.isSpending && $0.isEveryday
        }.map {
            $0.allowanceUnits(in: referenceDraft.currencyCode, rates: store.rates, unresolvedHold: max(0, referenceDraft.limit.minorUnits))
        }.clampedSum
        let expectedCap = max(0, referenceDraft.limit.minorUnits.subtractingClamped(billed).subtractingClamped(everyday))
        #expect(basis.reserveCap == expectedCap)
        #expect(basis.validateReserve(-1) == .invalid)
        #expect(basis.validateReserve(Decimal(basis.reserveCap + 10_000)) == .exceedsCap(Money.checked(major: Decimal(basis.reserveCap + 10_000), currencyCode: store.currencyCode)!))
        #expect(basis.validateReserve(0) == .valid(Money(minorUnits: 0, currencyCode: store.currencyCode)))

        // 3. Financial Recaps parity (7-day and 30-day)
        for weekly in [true, false] {
            let cached = store.financialRecapTotals(weekly: weekly)
            let end = cal.date(byAdding: .day, value: 1, to: today)!
            let start = cal.date(byAdding: .day, value: weekly ? -7 : -30, to: end)!
            let prevStart = cal.date(byAdding: .day, value: weekly ? -7 : -30, to: start)!
            let directCurrent = EverydayInsights.totals(store.payments, in: DateInterval(start: start, end: end), currency: store.currencyCode)
            let directPrevious = EverydayInsights.totals(store.payments, in: DateInterval(start: prevStart, end: start), currency: store.currencyCode)
            #expect(cached.previousStart == prevStart)
            #expect(cached.current == directCurrent)
            #expect(cached.previous == directPrevious)
            #expect(cached.topCategory == directCurrent.categories.max(by: { $0.value < $1.value })?.key)
        }

        // 4. Subscriptions parity
        let subsModel = store.subscriptionsModel
        let directSubSummary = SubscriptionSummary(
            bills: store.bills,
            today: today,
            currencyCode: store.currencyCode,
            rates: store.rates,
            calendar: cal
        )
        let directChanges = SubscriptionPriceChange.changes(for: directSubSummary.active, history: store.bills)
        #expect(subsModel.summary.monthly == directSubSummary.monthly)
        #expect(subsModel.summary.annual == directSubSummary.annual)
        #expect(subsModel.summary.active == directSubSummary.active)
        #expect(subsModel.priceChanges == directChanges)

        // 5. Savings Goals parity
        let goalsModel = store.savingsGoalsModel
        #expect(goalsModel.rows.count == 1)
        let row = goalsModel.rows[0]
        let directBalance = store.balance(of: savingsCard)
        let directNet = SavingsGoalForecast.recentContributions(card: savingsCard, payments: store.payments, today: today, calendar: cal)
        let directForecast = directNet.flatMap {
            SavingsGoalForecast.completionDate(target: goal.target, balance: directBalance, netContributions: $0, observedDays: 90, today: today, calendar: cal)
        }
        #expect(row.balance == directBalance)
        #expect(row.progress == goal.progress(balance: directBalance))
        #expect(row.estimatedCompletion == directForecast)
        #expect(row.canMove == true)

        // 6. Upcoming Bills Calendar parity (offset 0 and offset 3)
        for offset in [0, 3] {
            let monthModel = store.upcomingBillsMonthModel(monthOffset: offset)
            let monthInterval = UpcomingBillsCalendar.month(offset: offset, today: today, calendar: cal)!
            let directDays = UpcomingBillsCalendar.days(bills: store.bills, month: monthInterval, today: today, calendar: cal)
            let directOverdue = offset == 0 ? UpcomingBillsCalendar.overdue(bills: store.bills, today: today, calendar: cal) : []
            #expect(monthModel.days.map(\.date) == directDays.map(\.date))
            #expect(monthModel.days.flatMap(\.entries).map(\.id) == directDays.flatMap(\.entries).map(\.id))
            #expect(monthModel.overdue.map(\.date) == directOverdue.map(\.date))
        }
    }

    // MARK: - 2. Cache Coherence & Non-Invalidation

    @Test("Cache coherence: FX refresh preserves History search index, raw balances, and NL parse cache; AppLanguage switch invalidates search index")
    func cacheCoherenceAndLocaleInvalidation() {
        let (store, mainCard, _, _, _) = makeFixture(paymentCount: 200)
        let priorLanguage = UserDefaults.standard.string(forKey: AppLanguage.storageKey)
        defer {
            if let priorLanguage {
                UserDefaults.standard.set(priorLanguage, forKey: AppLanguage.storageKey)
            } else {
                UserDefaults.standard.removeObject(forKey: AppLanguage.storageKey)
            }
        }

        // Start in English
        UserDefaults.standard.set(AppLanguage.english.rawValue, forKey: AppLanguage.storageKey)

        // Warm caches
        _ = store.balance(of: mainCard)
        let enSections = store.daySections(matching: "Food shop", filter: .all)
        let nl1 = store.parsedNaturalSearch("groceries over 10")
        let balancesBuildsAfterWarm = store.balancesBuildCount
        let searchBuildsAfterWarm = store.searchIndexBuildCount
        let nlParsesAfterWarm = store.nlSearchParseCount
        #expect(!enSections.isEmpty)
        #expect(balancesBuildsAfterWarm == 1)
        #expect(searchBuildsAfterWarm == 1)
        #expect(nlParsesAfterWarm == 1)

        // Mutate exchange rates -> MUST NOT invalidate search index, raw balances, or NL search cache
        store.rates = RateTable(base: "USD", rates: ["EUR": Decimal(string: "0.95")!], updatedAt: store.now.addingTimeInterval(60))
        _ = store.balance(of: mainCard)
        _ = store.daySections(matching: "Food shop", filter: .all)
        let nl2 = store.parsedNaturalSearch("groceries over 10")
        #expect(store.balancesBuildCount == balancesBuildsAfterWarm)
        #expect(store.searchIndexBuildCount == searchBuildsAfterWarm)
        #expect(store.nlSearchParseCount == nlParsesAfterWarm)
        #expect(nl1 == nl2)

        // Switch AppLanguage to Russian -> MUST invalidate search index immediately & match Russian category name
        UserDefaults.standard.set(AppLanguage.russian.rawValue, forKey: AppLanguage.storageKey)
        let ruSections = store.daySections(matching: "Продукты", filter: .all)
        #expect(store.searchIndexBuildCount == searchBuildsAfterWarm + 1)
        #expect(!ruSections.isEmpty)

        // Edit Plan: typing 15 different reserve amounts rebuilds PlanDraftBasis ONLY ONCE
        let nextPayday = store.calendar.date(byAdding: .day, value: 20, to: store.startOfToday)!
        let startBuilds = store.planDraftBasisBuildCount
        for step in 0..<15 {
            let basis = store.planDraftBasis(payday: nextPayday, spendable: [:])
            _ = basis.validateReserve(Decimal(step * 10))
        }
        #expect(store.planDraftBasisBuildCount == startBuilds + 1)

        // Changing payday invalidates and rebuilds once
        let laterPayday = store.calendar.date(byAdding: .day, value: 25, to: store.startOfToday)!
        _ = store.planDraftBasis(payday: laterPayday, spendable: [:])
        #expect(store.planDraftBasisBuildCount == startBuilds + 2)
    }

    // MARK: - 3. Latency Benchmarks across 100 / 1,000 / 10,000 transactions

    @Test("Latency benchmarks across 100 / 1,000 / 10,000 payments (median, P95, max)")
    func latencyBenchmarksAcrossScales() {
        for count in [100, 1_000, 10_000] {
            let (store, _, _, _, _) = makeFixture(paymentCount: count)
            let payday = store.calendar.date(byAdding: .day, value: 20, to: store.startOfToday)!

            // Warm all caches once before measuring warm path
            _ = store.planDraftBasis(payday: payday, spendable: [:])
            _ = store.financialRecapTotals(weekly: true)
            _ = store.subscriptionsModel
            _ = store.savingsGoalsModel
            _ = store.upcomingBillsMonthModel(monthOffset: 0)
            _ = store.parsedNaturalSearch("coffee over 5")
            _ = store.daySections(matching: "Blue Bottle", filter: .all)

            let warmEditPlan = measureMs(iterations: 30) {
                let b = store.planDraftBasis(payday: payday, spendable: [:])
                _ = b.validateReserve(Decimal(250))
            }
            let warmRecaps = measureMs(iterations: 30) {
                _ = store.financialRecapTotals(weekly: true)
            }
            let warmSubs = measureMs(iterations: 30) {
                _ = store.subscriptionsModel
            }
            let warmGoals = measureMs(iterations: 30) {
                _ = store.savingsGoalsModel
            }
            let warmBills = measureMs(iterations: 30) {
                _ = store.upcomingBillsMonthModel(monthOffset: 0)
            }
            let warmNLParse = measureMs(iterations: 30) {
                _ = store.parsedNaturalSearch("coffee over 5")
            }
            // Warm History search: index is already warm; vary query slightly to exercise index scan (not daySectionsCache exact hit)
            let queries = ["Blue Bottle", "Blue Bottl", "Blue Bott", "Blue Bot", "Blue Bo"]
            var qIdx = 0
            let warmSearchScan = measureMs(iterations: 20) {
                let q = queries[qIdx % queries.count]
                qIdx += 1
                _ = store.daySections(matching: q, filter: .all)
            }

            // Multilingual (RU / KK) non-ASCII warm History search using the correctness-preserving Unicode fallback
            let ruLocale = Locale(identifier: "ru")
            let kkLocale = Locale(identifier: "kk")
            _ = store.daySections(matching: "Продукты", filter: .all, locale: ruLocale)
            let ruQueries = ["Продукты", "Продукт", "Продук", "Проду", "Прод"]
            var ruIdx = 0
            let warmSearchRU = measureMs(iterations: 20) {
                let q = ruQueries[ruIdx % ruQueries.count]
                ruIdx += 1
                _ = store.daySections(matching: q, filter: .all, locale: ruLocale)
            }
            _ = store.daySections(matching: "Азық", filter: .all, locale: kkLocale)
            let kkQueries = ["Азық-түлік", "Азық-түл", "Азық-тү", "Азық", "Азы"]
            var kkIdx = 0
            let warmSearchKK = measureMs(iterations: 20) {
                let q = kkQueries[kkIdx % kkQueries.count]
                kkIdx += 1
                _ = store.daySections(matching: q, filter: .all, locale: kkLocale)
            }

            print("BENCH[\(count)] EditPlanReserve: median=\(String(format: "%.3f", warmEditPlan.median))ms p95=\(String(format: "%.3f", warmEditPlan.p95))ms max=\(String(format: "%.3f", warmEditPlan.max))ms")
            print("BENCH[\(count)] WarmRecaps:      median=\(String(format: "%.3f", warmRecaps.median))ms p95=\(String(format: "%.3f", warmRecaps.p95))ms max=\(String(format: "%.3f", warmRecaps.max))ms")
            print("BENCH[\(count)] WarmSubs:        median=\(String(format: "%.3f", warmSubs.median))ms p95=\(String(format: "%.3f", warmSubs.p95))ms max=\(String(format: "%.3f", warmSubs.max))ms")
            print("BENCH[\(count)] WarmGoals:       median=\(String(format: "%.3f", warmGoals.median))ms p95=\(String(format: "%.3f", warmGoals.p95))ms max=\(String(format: "%.3f", warmGoals.max))ms")
            print("BENCH[\(count)] WarmBillsCal:    median=\(String(format: "%.3f", warmBills.median))ms p95=\(String(format: "%.3f", warmBills.p95))ms max=\(String(format: "%.3f", warmBills.max))ms")
            print("BENCH[\(count)] WarmNLParse:     median=\(String(format: "%.3f", warmNLParse.median))ms p95=\(String(format: "%.3f", warmNLParse.p95))ms max=\(String(format: "%.3f", warmNLParse.max))ms")
            print("BENCH[\(count)] WarmHistoryScan: median=\(String(format: "%.3f", warmSearchScan.median))ms p95=\(String(format: "%.3f", warmSearchScan.p95))ms max=\(String(format: "%.3f", warmSearchScan.max))ms")
            print("BENCH[\(count)] WarmHistoryRU:   median=\(String(format: "%.3f", warmSearchRU.median))ms p95=\(String(format: "%.3f", warmSearchRU.p95))ms max=\(String(format: "%.3f", warmSearchRU.max))ms")
            print("BENCH[\(count)] WarmHistoryKK:   median=\(String(format: "%.3f", warmSearchKK.median))ms p95=\(String(format: "%.3f", warmSearchKK.p95))ms max=\(String(format: "%.3f", warmSearchKK.max))ms")

            #expect(warmEditPlan.p95 < 1.0)
            #expect(warmRecaps.p95 < 1.0)
            #expect(warmSubs.p95 < 1.0)
            #expect(warmGoals.p95 < 1.0)
            #expect(warmBills.p95 < 1.0)
            #expect(warmNLParse.p95 < 1.0)
            if count == 10_000 {
                #expect(warmSearchScan.median < 8.0)
                #expect(warmSearchScan.p95 < 8.0)
            }
        }
    }

    @Test("NL cache tracks calendar week rules and date labels use the requested locale")
    func naturalSearchCalendarAndLocale() {
        let (store, _, _, _, _) = makeFixture(paymentCount: 100)
        var calendar = store.calendar
        calendar.firstWeekday = 1
        store.calendar = calendar
        let english = Locale(identifier: "en")
        let first = store.parsedNaturalSearch("this week", locale: english)
        let builds = store.nlSearchParseCount
        calendar.firstWeekday = 2
        store.calendar = calendar
        let second = store.parsedNaturalSearch("this week", locale: english)
        #expect(store.nlSearchParseCount == builds + 1)
        #expect(first != second)
        for identifier in ["en", "ru", "kk"] {
            let locale = Locale(identifier: identifier)
            let parsed = store.parsedNaturalSearch("yesterday", locale: locale)
            guard case .dateRange(_, let label)? = parsed.conditions.first else {
                Issue.record("Missing date condition")
                continue
            }
            #expect(label == AppLanguage.localized("Yesterday", locale: locale))
        }
    }

    @Test("Indexed History matches Swift grapheme search across Unicode and account names")
    func unicodeHistoryParity() {
        let (store, _, savingsCard, _, _) = makeFixture(paymentCount: 100)
        var payments = store.payments
        let notes = ["CAFÉ", "Cafe\u{301}", "Ｃａｆｅ", "Кофе", "Қазақша", "👩‍💻", "👍🏽", "🇰🇿", "a\r\nb", "İstanbul", "Straße", "plain coffee"]
        for (index, note) in notes.enumerated() {
            payments[index].note = note
        }
        store.payments = payments
        for identifier in ["en", "ru", "kk"] {
            let locale = Locale(identifier: identifier)
            for query in ["cafe", "CAFÉ", "кофе", "ҚАЗАҚША", "👩", "👩‍💻", "👍", "👍🏽", "🇰", "🇰🇿", "\n", "istanbul", "strasse", savingsCard.name, "not found"] {
                let needle = MoneyStore.folded(query.trimmingCharacters(in: .whitespaces), locale: locale)
                let expected = payments.filter { payment in
                    if needle.isEmpty { return true }
                    let fields = [
                        payment.note, store.categoryName(payment.category, locale: locale),
                        payment.amount.decimalValue.description, store.card(id: payment.cardID)?.name ?? "",
                        payment.destinationCardID.flatMap { store.card(id: $0)?.name } ?? ""
                    ]
                    return MoneyStore.folded(fields.joined(separator: "\u{1F}"), locale: locale).contains(needle)
                }.map(\.id)
                let actual = store.daySections(matching: query, filter: .all, locale: locale).flatMap(\.payments).map(\.id)
                #expect(Set(actual) == Set(expected), "Search parity: \(identifier) / \(query)")
            }
        }
    }

}
