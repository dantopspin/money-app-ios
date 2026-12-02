import Foundation
import Testing
@testable import MoneyApp

/// Adversarial, deterministic fixtures. No live rates, persistence writer, or network.
/// A failing assertion is a finding, not a reason to change the expected value.
@Suite("Stress and chaos", .serialized)
@MainActor
struct StressAndChaosTests {
    private func calendar(_ zone: String = "UTC") -> Calendar {
        var value = Calendar(identifier: .gregorian)
        value.timeZone = TimeZone(identifier: zone)!
        return value
    }

    private func date(_ y: Int, _ m: Int, _ d: Int, in cal: Calendar, hour: Int = 0) -> Date {
        cal.date(from: DateComponents(year: y, month: m, day: d, hour: hour))!
    }

    private func money(_ units: Int, _ code: String = "GBP") -> Money {
        Money(minorUnits: units, currencyCode: code)
    }

    private func makeStore(plan: SpendingPlan, now: Date, cal: Calendar, cards: [Card], payments: [Payment] = [], bills: [Bill] = [], archived: [CycleSummary] = []) -> MoneyStore {
        MoneyStore(snapshot: MoneySnapshot(cards: cards, payments: payments, bills: bills, plan: plan,
            checkItems: [], archivedCycles: archived, defaultCardID: cards.first?.id), now: now, calendar: cal)
    }

    private func assertFinite(_ allowance: DailyAllowance) {
        #expect(allowance.daysLeft >= 1)
        #expect(allowance.ringProgress.isFinite)
        #expect((0...1).contains(allowance.ringProgress))
        #expect(Double(allowance.remainingToday).isFinite)
    }

    private func assertReferences(_ store: MoneyStore) {
        let ids = Set(store.cards.map(\.id))
        #expect(!ids.isEmpty)
        #expect(store.defaultCardID.map { ids.contains($0) } ?? true)
        for p in store.payments where p.addedBy == nil {
            #expect(ids.contains(p.cardID), "Dangling source: \(p.id)")
            #expect(p.destinationCardID.map { ids.contains($0) && $0 != p.cardID } ?? true)
        }
    }

    @Test("Monthly payday preserves its original 31st anchor", arguments: [2027, 2028])
    func monthEndPayday(year: Int) throws {
        let cal = calendar()
        let jan = date(year, 1, 31, in: cal)
        let expected = [date(year, 2, year == 2028 ? 29 : 28, in: cal),
                        date(year, 3, 31, in: cal), date(year, 4, 30, in: cal),
                        date(year, 5, 31, in: cal), date(year, 6, 30, in: cal),
                        date(year, 7, 31, in: cal), date(year, 8, 31, in: cal),
                        date(year, 9, 30, in: cal), date(year, 10, 31, in: cal)]
        let card = Card(name: "Cash", currencyCode: "GBP", tint: .violet, openingBalance: 100_000)
        let plan = SpendingPlan(limit: money(100_000), start: date(year, 1, 1, in: cal), end: jan, rhythm: .monthly)
        let store = makeStore(plan: plan, now: jan, cal: cal, cards: [card])
        for payday in expected {
            #expect(store.rollCyclesIfNeeded())
            #expect(store.plan.start < store.plan.end)
            #expect(store.plan.end == payday, "Expected \(payday), actual \(store.plan.end)")
            assertFinite(store.allowance)
            // Drive the real current boundary even if an earlier assertion fails.
            store.now = store.plan.end
        }
    }

    @Test func changingPaydayWithExistingObligations() throws {
        let cal = calendar()
        let start = date(2027, 4, 1, in: cal)
        let now = date(2027, 4, 15, in: cal)
        let card = Card(name: "Cash", currencyCode: "GBP", tint: .violet, openingBalance: 100_000)
        let payment = Payment(amount: money(4_000), category: .groceries, cardID: card.id, date: start)
        let bill = Bill(name: "Rent", amount: money(20_000), dueDate: date(2027, 4, 25, in: cal))
        let plan = SpendingPlan(limit: money(100_000), start: start, end: date(2027, 5, 1, in: cal), rhythm: .monthly)
        let store = makeStore(plan: plan, now: now, cal: cal, cards: [card], payments: [payment], bills: [bill])
        for proposed in [date(2027, 5, 15, in: cal), date(2027, 4, 20, in: cal), date(2027, 4, 1, in: cal)] {
            store.updatePlan(payday: proposed, rhythm: .monthly)
            #expect(store.plan.start < store.plan.end)
            #expect(store.plan.contains(now))
            #expect(store.payments == [payment])
            #expect(store.bills.contains { $0.id == bill.id })
            assertFinite(store.allowance)
            #expect(store.allowance == AllowanceCalculator.compute(plan: store.plan, payments: store.payments, bills: store.bills, now: now, calendar: cal))
        }
    }

    @Test("Half-open midnight boundaries in three timezones", arguments: ["UTC", "America/New_York", "Asia/Almaty"])
    func midnightBoundary(zone: String) throws {
        let cal = calendar(zone)
        // New York crosses the spring DST boundary in this cycle.
        let start = date(2027, 3, 1, in: cal)
        let payday = date(2027, 4, 1, in: cal)
        let card = Card(name: "Cash", currencyCode: "GBP", tint: .violet, openingBalance: 100_000)
        let before = Payment(amount: money(101), category: .groceries, cardID: card.id, date: payday.addingTimeInterval(-1))
        let after = Payment(amount: money(203), category: .groceries, cardID: card.id, date: payday)
        let plan = SpendingPlan(limit: money(100_000), start: start, end: payday, rhythm: .monthly)
        let store = makeStore(plan: plan, now: payday, cal: cal, cards: [card], payments: [before, after])
        #expect(store.rollCyclesIfNeeded())
        #expect(store.archivedCycles.last?.spent.minorUnits == 101)
        #expect(store.plan.start == payday)
        #expect(store.cardCycleFlows[card.id]?.expenses == 203)
        #expect(ChartsModel(store: store).totalSpent == 203)
        #expect(ChartsModel(store: store, offset: -1).totalSpent == 101)
        #expect(store.allowance.spentToday == 203)
        // A timezone change must not mutate stored timestamps or ledger identities.
        store.calendar = calendar("Pacific/Auckland")
        #expect(store.payments == [before, after])
        #expect(store.cardCycleFlows[card.id]?.expenses == 203)
    }

    @Test func finalDayAndOutOfRangePayments() {
        let cal = calendar()
        let start = date(2027, 1, 1, in: cal)
        let now = date(2027, 1, 31, in: cal, hour: 12)
        let end = date(2027, 2, 1, in: cal)
        let card = Card(name: "Cash", currencyCode: "GBP", tint: .violet, openingBalance: 10_000)
        let plan = SpendingPlan(limit: money(10_000), start: start, end: end)
        let payments = [
            Payment(amount: money(5_000), category: .groceries, cardID: card.id, date: date(1990, 1, 1, in: cal)),
            Payment(amount: money(11_000), category: .groceries, cardID: card.id, date: now),
            Payment(amount: money(8_000), category: .groceries, cardID: card.id, date: date(2090, 1, 1, in: cal))
        ]
        let store = makeStore(plan: plan, now: now, cal: cal, cards: [card], payments: payments)
        #expect(store.allowance.daysLeft == 1)
        #expect(store.allowance.dailyAmount == 10_000)
        #expect(store.allowance.remainingToday == -1_000)
        #expect(store.allowance.tomorrowAmount == nil)
        #expect(ChartsModel(store: store).totalSpent == 11_000)
        assertFinite(store.allowance)
    }

    @Test func overReservedAndOverBudget() throws {
        let cal = calendar()
        let start = date(2027, 1, 1, in: cal)
        let end = date(2027, 1, 11, in: cal)
        let card = Card(name: "Cash", currencyCode: "GBP", tint: .violet, openingBalance: 10_000)
        var plan = SpendingPlan(limit: money(10_000), start: start, end: end)
        plan.setAside = 20_000
        let bill = Bill(name: "Rent", amount: money(15_000), dueDate: start)
        let store = makeStore(plan: plan, now: start, cal: cal, cards: [card], bills: [bill])
        #expect(store.allowance.dailyAmount == -2_500)
        assertFinite(store.allowance)
        let utilization = try #require(ChartsModel(store: store).utilization)
        #expect(utilization.reserved == 35_000)
        #expect(utilization.overBy == 25_000)
        #expect(utilization.remaining == 0)
        store.setAside(Int.max)
        #expect((store.plan.setAside ?? 0) <= store.plan.limit.minorUnits)

        let clean = SpendingPlan(limit: money(10_000), start: start, end: end)
        let cleanStore = makeStore(plan: clean, now: start, cal: cal, cards: [card])
        let daily = cleanStore.allowance.dailyAmount
        #expect(cleanStore.save(Payment(amount: money(daily * 10), category: .groceries, cardID: card.id, date: start)))
        #expect(cleanStore.allowance.remainingToday == daily - daily * 10)
        assertFinite(cleanStore.allowance)
    }

    @Test func paidBillCountedExactlyOnceAndUndoCardDeletion() throws {
        let cal = calendar()
        let start = date(2027, 1, 1, in: cal)
        let end = date(2027, 2, 1, in: cal)
        let a = Card(name: "Cash", currencyCode: "GBP", tint: .violet, openingBalance: 100_000)
        let b = Card(name: "Backup", currencyCode: "GBP", tint: .lavender, openingBalance: 50_000)
        let plan = SpendingPlan(limit: money(150_000), start: start, end: end)
        let bill = Bill(name: "Rent", amount: money(20_000), dueDate: start)
        let store = makeStore(plan: plan, now: start, cal: cal, cards: [a,b], bills: [bill])
        let before = store.allowance
        let reserve = try #require(ChartsModel(store: store).utilization)
        #expect(store.markPaid(bill))
        #expect(store.allowance == before)
        let paid = try #require(ChartsModel(store: store).utilization)
        #expect(paid.spent == 20_000)
        #expect(paid.reserved == 0)
        #expect(paid.remaining == reserve.remaining)
        let payment = try #require(store.payments.first)
        // Mark paid itself does not offer Undo in this build. Delete its payment,
        // then exercise the actual Undo path, restoring the paid mark.
        store.delete(payment)
        #expect(store.bills.first { $0.id == bill.id }?.isPaid == false)
        store.undoLastChange()
        #expect(store.bills.first { $0.id == bill.id }?.isPaid == true)
        #expect(store.payments.contains { $0.id == payment.id })
        store.deleteCard(id: a.id)
        #expect(store.payments.isEmpty)
        #expect(store.bills.first { $0.id == bill.id }?.isPaid == true)
        store.undoLastChange()
        assertReferences(store)
        #expect(store.payments.isEmpty)
        store.deleteCard(id: b.id)
        #expect(store.cards.map(\.id) == [b.id])
        assertReferences(store)
    }

    @Test func deletingCardInvalidatesPendingUndoAndTransferLegs() {
        let cal = calendar()
        let start = date(2027, 1, 1, in: cal)
        let a = Card(name: "A", currencyCode: "GBP", tint: .violet, openingBalance: 100_000)
        let b = Card(name: "B", currencyCode: "GBP", tint: .lavender, openingBalance: 100_000)
        let plan = SpendingPlan(limit: money(200_000), start: start, end: date(2027, 2, 1, in: cal))
        let store = makeStore(plan: plan, now: start, cal: cal, cards: [a,b])
        let move = Payment(kind: .move, amount: money(200), category: .other, cardID: a.id, date: start, destinationCardID: b.id, destinationAmount: money(200))
        #expect(store.save(move))
        let payment = Payment(amount: money(100), category: .groceries, cardID: b.id, date: start)
        #expect(store.save(payment))
        store.delete(payment)
        store.deleteCard(id: b.id)
        store.undoLastChange()
        #expect(store.payments.isEmpty)
        #expect(store.cardCycleFlows.keys.count == 1)
        assertReferences(store)
    }

    @Test("Large major-unit amounts and zero-decimal currencies", arguments: ["JPY", "KRW", "KZT"])
    func hugeCurrency(code: String) throws {
        let cal = calendar()
        let start = date(2027, 1, 1, in: cal)
        let end = date(2027, 1, 11, in: cal)
        let amount = try #require(Money.checked(major: 999_999_999, currencyCode: code))
        #expect(amount.decimalValue == Decimal(999_999_999))
        if code != "KZT" { #expect(amount.fractionDigits == 0) }
        let card = Card(name: code, currencyCode: code, tint: .violet, openingBalance: amount.minorUnits)
        let plan = SpendingPlan(limit: amount, start: start, end: end)
        let payment = Payment(amount: amount, category: .groceries, cardID: card.id, date: start)
        let store = makeStore(plan: plan, now: start, cal: cal, cards: [card], payments: [payment])
        #expect(store.cardCycleFlows[card.id]?.expenses == amount.minorUnits)
        #expect(ChartsModel(store: store).totalSpent == amount.minorUnits)
        #expect(store.allowance.dailyAmount == AllowanceCalculator.divideRounded(amount.minorUnits, by: 10))
        assertFinite(store.allowance)
        let locale = Locale(identifier: "en_US")
        let zero = try #require(Money.checked(major: Decimal(string: "-0.00001")!, currencyCode: code))
        #expect(zero.minorUnits == 0)
        #expect(zero.formatted(locale: locale) == Money.zero(code).formatted(locale: locale))
        #expect(!amount.formatted(locale: locale).isEmpty)
        #expect(!amount.compactFormatted(locale: locale).isEmpty)
    }

    @Test func missingFXAndMovesNeverInventSpending() throws {
        let cal = calendar()
        let start = date(2027, 1, 1, in: cal)
        let gbp = Card(name: "GBP", currencyCode: "GBP", tint: .violet, openingBalance: 100_000)
        let jpy = Card(name: "JPY", currencyCode: "JPY", tint: .lavender, openingBalance: 100_000)
        let krw = Card(name: "KRW", currencyCode: "KRW", tint: .violet, openingBalance: 100_000)
        let plan = SpendingPlan(limit: money(100_000), start: start, end: date(2027, 2, 1, in: cal))
        let store = makeStore(plan: plan, now: start, cal: cal, cards: [gbp,jpy,krw])
        store.rates = nil
        let foreign = Payment(amount: money(900, "JPY"), category: .groceries, cardID: jpy.id, date: start)
        #expect(store.save(foreign))
        let move = Payment(kind: .move, amount: money(100), category: .other, cardID: gbp.id, date: start, destinationCardID: jpy.id, destinationAmount: money(200, "JPY"))
        #expect(store.save(move))
        let unsupported = Payment(kind: .move, amount: money(100, "JPY"), category: .other, cardID: jpy.id, date: start, destinationCardID: krw.id, destinationAmount: money(200, "KRW"))
        #expect(!store.save(unsupported))
        #expect(store.pendingConversionCount == 1)
        #expect(store.cardCycleFlows[gbp.id] == CardCycleFlow())
        #expect(store.cardCycleFlows[jpy.id] == CardCycleFlow(income: 0, expenses: 900))
        #expect(store.cardCycleFlows[krw.id] == CardCycleFlow())
        let chart = ChartsModel(store: store)
        #expect(chart.unvaluedCount == 1)
        #expect(chart.totalSpent == 0)
        #expect(chart.categorySlices.isEmpty)
        #expect(chart.paceRemaining == nil)
    }

    @Test func chartExtremesAndPaceThreshold() throws {
        let cal = calendar()
        let start = date(2027, 1, 1, in: cal)
        let end = date(2027, 1, 11, in: cal)
        let card = Card(name: "Cash", currencyCode: "GBP", tint: .violet, openingBalance: 1_000)
        var plan = SpendingPlan(limit: money(1_000), start: start, end: end)
        let store = makeStore(plan: plan, now: start, cal: cal, cards: [card])
        #expect(ChartsModel(store: store).totalSpent == 0)
        #expect(ChartsModel(store: store).categorySlices.isEmpty)
        #expect(ChartsModel(store: store).utilization?.remaining == 1_000)
        plan.limit = money(0)
        store.plan = plan
        #expect(ChartsModel(store: store).utilization == nil)
        plan.limit = money(1_000)
        store.plan = plan
        let large = Payment(amount: money(100_000), category: .groceries, cardID: card.id, date: start)
        let tiny = Payment(amount: money(1), category: .transport, cardID: card.id, date: start)
        #expect(store.save(large))
        #expect(store.save(tiny))
        let first = ChartsModel(store: store)
        #expect(first.totalSpent == 100_001)
        #expect(first.utilization?.overBy == 99_001)
        #expect(first.paceRemaining == nil)
        store.now = date(2027, 1, 3, in: cal)
        let third = ChartsModel(store: store)
        #expect(third.paceRemaining == 1_000 - 33_334 * 10)
        let slice = try #require(third.categorySlices.first { $0.category == .transport })
        let share = ChartsModel.categoryShare(slice, in: third.categorySlices)
        #expect(share.isFinite && share > 0 && share < 0.001)
        let sum = third.categorySlices.map { ChartsModel.categoryShare($0, in: third.categorySlices) }.reduce(0,+)
        #expect(abs(sum - 1) < 0.000_000_001)
        #expect(third.weekendShare(calendar: cal).isFinite)
    }

    private func key(_ char: Character) -> AmountInput.Key? {
        switch char {
        case "+": .operation(.add)
        case "-": .operation(.subtract)
        case "*": .operation(.multiply)
        case "/": .operation(.divide)
        case ".": .decimal
        default: char.isASCII ? char.wholeNumberValue.map { .digit($0) } : nil
        }
    }

    @Test("Hostile keypad sequences", arguments: ["5++--**//5", "+++", "---", "100/0", "0/0", "12.34.56", "...", "*50", "50+", "9999999999999999999999999", "", "🧨العربيةעברית\u{0000}\u{001F}"])
    func hostileKeypad(raw: String) {
        for digits in [0,2,3] {
            var input = AmountInput(fractionDigits: digits)
            for char in raw {
                if let k = key(char) { input.press(k) }
                #expect(input.minorUnits >= 0 && input.minorUnits <= input.maxMinorUnits, "Input \(raw), decimals \(digits)")
            }
            let scale = digits == 0 ? 1 : (digits == 2 ? 100 : 1_000)
            if raw == "100/0" { #expect(input.minorUnits == 100 * scale) }
            if raw == "0/0" || raw == "" || raw == "+++" || raw == "---" { #expect(input.minorUnits == 0) }
            if raw == "*50" || raw == "50+" { #expect(input.minorUnits == 50 * scale) }
            if raw.hasPrefix("9999999999999") { #expect(input.minorUnits == 999_999_999_999 * scale) }
        }
    }

    @Test("Raw amount initializer is safe for malformed pasted operands", arguments: ["", "...", "12.34.56", "5++--**//5", "+++", "---", "100/0", "0/0", "*50", "50+", "-50", "9999999999999999999999999", "🧨العربيةעברית\u{0000}\u{001F}"])
    func hostileRawOperand(raw: String) {
        // This initializer is not a full expression parser. Assert its documented
        // amount invariant rather than inventing a grammar for malformed text.
        let input = AmountInput(fractionDigits: 2, text: raw)
        #expect(input.minorUnits >= 0 && input.minorUnits <= input.maxMinorUnits, "Raw operand \(raw.debugDescription)")
        #expect(!AmountDisplay.resultText(input, currencyCode: "GBP", locale: Locale(identifier: "en_US")).isEmpty)
    }

    @Test func rawOperandRepresentableWholeMustNotOverflowWhenScaled() {
        // Int("9223372036854775807") succeeds; multiplying it by 100 must not trap.
        let raw = String(Int.max)
        print("BENCH hostile raw operand before evaluation: \(raw)")
        let input = AmountInput(fractionDigits: 2, text: raw)
        #expect(input.minorUnits >= 0 && input.minorUnits <= input.maxMinorUnits)
    }

    @Test func hostileNamesNotesAndDateHelpers() {
        let cal = calendar()
        let now = date(2027, 1, 1, in: cal)
        let editor = CardEditorModel(card: nil, defaultCurrency: "GBP")
        editor.name = " \t "
        #expect(!editor.canSave)
        editor.name = String(repeating: "A", count: 200)
        #expect(editor.canSave)
        let card = editor.makeCard()
        #expect(card.name.count == 200)
        #expect(editor.preview(balance: nil).name == card.name)
        let note = "🧾 العربية עברית \u{001F} coffee"
        let plan = SpendingPlan(limit: money(10_000), start: now, end: date(2027, 2, 1, in: cal))
        let store = makeStore(plan: plan, now: now, cal: cal, cards: [card])
        let payment = Payment(amount: money(100), category: .groceries, cardID: card.id, note: note, date: now)
        #expect(store.save(payment))
        #expect(store.daySections(matching: "العربية", filter: .all).flatMap(\.payments).map(\.id) == [payment.id])
        let model = AddPaymentModel(editing: nil, currencyCode: "GBP")
        model.note = note
        model.suggestCategory(from: store.payments)
        #expect(model.suggestedCategory == .groceries)
        let range = HistoryDateRange(start: date(1900, 1, 1, in: cal), end: now)
        #expect(range.contains(now, calendar: cal))
        #expect(!HistoryDateRange.compactConfirmationLabel(for: range, cycle: nil, today: now, calendar: cal, locale: Locale(identifier: "ar")).isEmpty)
        for raw in ["", "🧨العربيةעברית\u{0000}", "999999999999999999999999999999"] {
            #expect(SpokenPaymentParser.parse(raw, fractionDigits: 2).isEmpty)
        }
    }

    private func timed<T>(_ name: String, _ work: () -> T) -> T {
        let clock = ContinuousClock()
        let start = clock.now
        let result = work()
        let duration = start.duration(to: clock.now)
        let ms = Double(duration.components.seconds) * 1_000 + Double(duration.components.attoseconds) / 1e15
        print("BENCH stress 5000 \(name): \(ms) ms")
        // Loose smoke ceiling, not a target for a single UI frame.
        #expect(ms < 10_000, "Pathological latency in \(name)")
        return result
    }

    @Test func heavyStoreHotPathsAndMutationBursts() throws {
        let cal = calendar()
        let start = date(2025, 1, 1, in: cal)
        let current = date(2027, 1, 1, in: cal)
        let end = date(2027, 2, 1, in: cal)
        let now = date(2027, 1, 25, in: cal, hour: 23)
        let codes = ["GBP","JPY","KRW","KZT","USD"]
        let cards = (0..<15).map { Card(name: "Card \($0)", currencyCode: codes[$0 % codes.count], tint: .violet, openingBalance: 1_000_000) }
        let payments: [Payment] = (0..<5_000).map { i in
            let month = i % 25
            let day = (i / 25) % 24
            let monthStart = cal.date(byAdding: .month, value: month, to: start)!
            let when = cal.date(byAdding: .hour, value: day * 24 + (i / 600) % 24, to: monthStart)!
            let card = cards[(i / 25) % cards.count]
            let units = 100 + i % 900
            var p = Payment(amount: money(units, card.currencyCode), planAmount: money(units), category: i % 2 == 0 ? .groceries : .transport, cardID: card.id, note: i % 4 == 0 ? "Coffee" : "Train", date: when)
            // Fixture's historical FX is frozen, rather than fetching live rates.
            if card.currencyCode != "GBP" { p.planRate = p.planAmount.decimalValue / p.amount.decimalValue }
            return p
        }
        var bills = (0..<40).map { i in Bill(name: "Bill \(i)", amount: money(100 + i), dueDate: cal.date(byAdding: .day, value: i % 28, to: current)!, repeats: .monthly) }
        // 40 distinct obligations, no additional occurrences materialized for this benchmark.
        for i in bills.indices { bills[i].seriesClosed = true }
        let archived = (0..<24).map { i -> CycleSummary in
            let a = cal.date(byAdding: .month, value: i, to: start)!
            let b = cal.date(byAdding: .month, value: i + 1, to: start)!
            return CycleSummary(start: a, end: b, limit: money(1_000_000), spent: money(payments.filter { $0.date >= a && $0.date < b }.reduce(0) { $0 + $1.planAmount.minorUnits }), billsPaid: 0, billsDue: 0)
        }
        let plan = SpendingPlan(limit: money(1_000_000), start: current, end: end, rhythm: .monthly)
        let store = makeStore(plan: plan, now: now, cal: cal, cards: cards, payments: payments, bills: bills, archived: archived)
        #expect(store.payments.count == 5_000 && store.cards.count == 15 && store.bills.count == 40 && store.archivedCycles.count == 24)
        let allowance = timed("allowance cold") { store.allowance }
        #expect(allowance == timed("allowance direct") { AllowanceCalculator.compute(plan: plan, payments: payments, bills: bills, now: now, calendar: cal) })
        #expect(allowance == timed("allowance warm") { store.allowance })
        assertFinite(allowance)
        let flows = timed("flows cold") { store.cardCycleFlows }
        #expect(flows == timed("flows warm") { store.cardCycleFlows })
        for card in cards {
            let expected = payments.filter { $0.cardID == card.id && plan.contains($0.date) }.reduce(0) { $0 + $1.amount.minorUnits }
            #expect(flows[card.id] == CardCycleFlow(income: 0, expenses: expected))
        }
        let chart = timed("charts current") { ChartsModel(store: store) }
        #expect(chart.totalSpent == payments.filter { plan.contains($0.date) && $0.date <= now }.reduce(0) { $0 + $1.planAmount.minorUnits })
        let historyCharts = timed("charts all 24 historical") { (1...24).map { ChartsModel(store: store, offset: -$0) } }
        #expect(historyCharts.map(\.totalSpent) == archived.reversed().map { $0.spent.minorUnits })
        #expect(historyCharts.map(\.cycleLimit) == Array(repeating: Optional(1_000_000), count: 24))
        let all = timed("history cold") { store.daySections(matching: "", filter: .all) }
        #expect(Set(all.flatMap(\.payments).map(\.id)) == Set(payments.map(\.id)))
        let search = timed("history search cold") { store.daySections(matching: "coffee", filter: .moneyOut) }
        #expect(Set(search.flatMap(\.payments).map(\.id)) == Set(payments.filter { $0.note == "Coffee" }.map(\.id)))
        #expect(search == timed("history search warm") { store.daySections(matching: "coffee", filter: .moneyOut) })
        let range = HistoryDateRange(start: current, end: now)
        let filtered = timed("history date filter") { store.daySections(matching: "", filter: .moneyOut, range: range) }
        #expect(Set(filtered.flatMap(\.payments).map(\.id)) == Set(payments.filter { range.contains($0.date, calendar: cal) }.map(\.id)))
        timed("20 add edit delete undo bursts") {
            let card = cards[0]
            let initial = flows[card.id]?.expenses ?? 0
            for i in 1...20 {
                var p = Payment(amount: money(i), category: .groceries, cardID: card.id, date: now)
                #expect(store.save(p))
                #expect(store.cardCycleFlows[card.id]?.expenses == initial + i)
                p.amount = money(i + 1)
                #expect(store.save(p))
                #expect(store.cardCycleFlows[card.id]?.expenses == initial + i + 1)
                store.delete(p)
                #expect(store.cardCycleFlows[card.id]?.expenses == initial)
                store.undoLastChange()
                #expect(store.cardCycleFlows[card.id]?.expenses == initial + i + 1)
                store.delete(p, offersUndo: false)
                #expect(store.cardCycleFlows == flows)
            }
        }
        #expect(store.payments == payments)
        #expect(store.cardCycleFlows == flows)
        #expect(ChartsModel(store: store).categorySlices == chart.categorySlices)
        assertReferences(store)
    }

    @Test func legacyPlanDecodesAndKeepsMonthlyPaydayAnchor() throws {
        let cal = calendar()
        let jan = date(2027, 1, 31, in: cal)
        let original = SpendingPlan(limit: money(100_000), start: date(2027, 1, 1, in: cal), end: jan, rhythm: .monthly)
        let encoded = try JSONEncoder().encode(original)
        var legacy = try #require(JSONSerialization.jsonObject(with: encoded) as? [String: Any])
        legacy.removeValue(forKey: "monthlyAnchorDay")
        let decoded = try JSONDecoder().decode(SpendingPlan.self, from: JSONSerialization.data(withJSONObject: legacy))
        #expect(decoded.end == jan)
        #expect(decoded.resolvedMonthlyAnchor(calendar: cal) == 31)
        let feb = try #require(CycleRoller.roll(plan: decoded, bills: [], payments: [], cards: [], now: jan, calendar: cal))
        #expect(feb.plan.end == date(2027, 2, 28, in: cal))
        #expect(feb.plan.monthlyAnchorDay == 31)
        let restored = try JSONDecoder().decode(SpendingPlan.self, from: JSONEncoder().encode(feb.plan))
        let march = try #require(CycleRoller.roll(plan: restored, bills: [], payments: [], cards: [], now: restored.end, calendar: cal))
        #expect(march.plan.end == date(2027, 3, 31, in: cal))
        let card = Card(name: "Cash", currencyCode: "GBP", tint: .violet, openingBalance: 100_000)
        let store = makeStore(plan: march.plan, now: march.plan.start, cal: cal, cards: [card])
        store.updatePlan(payday: date(2027, 3, 20, in: cal), rhythm: .monthly)
        #expect(store.plan.monthlyAnchorDay == 20)
        store.now = store.plan.end
        #expect(store.rollCyclesIfNeeded())
        #expect(store.plan.end == date(2027, 4, 20, in: cal))
    }
}
