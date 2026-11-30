import Foundation
import Testing
@testable import MoneyApp

/// Property tests: each runs a rule against hundreds of random inputs. The
/// generator is seeded, so a failure names the case and reruns the same way.
///
/// Each rule guards a bug that was fixed (named in its comment) or a promise the
/// app makes. The few known counterexamples are pinned as plain tests at the end.
@MainActor
struct PropertyTests {
    static let runs = 500

    // MARK: Amount input (calculator keypad)

    /// Fixed: an amount is a size; the calculator never shows a negative (12 − 20).
    /// Fixed here: 999,999,999,999 × 999,999,999,999 overflowed Int, which could
    /// crash on the next + or show nonsense. Now capped at 12 whole digits.
    @Test func amountIsNeverNegativeOrPastTheCap() {
        var rng = SeededGenerator(seed: 1)
        for run in 0..<Self.runs {
            let digits = [0, 2, 3].randomElement(using: &rng) ?? 2
            var input = AmountInput(fractionDigits: digits)
            for _ in 0..<Int.random(in: 1...40, using: &rng) {
                input.press(randomKey(&rng))
                #expect(input.minorUnits >= 0, "run \(run): \(input)")
                #expect(input.minorUnits <= input.maxMinorUnits, "run \(run): \(input)")
            }
        }
    }

    /// Typing digits (no operators) gives exactly that number.
    @Test func typedDigitsAreTheAmount() {
        var rng = SeededGenerator(seed: 2)
        for run in 0..<Self.runs {
            let whole = Int.random(in: 0...999_999, using: &rng)
            let cents = Int.random(in: 0...99, using: &rng)
            var input = AmountInput(fractionDigits: 2)
            for character in "\(whole).\(cents < 10 ? "0" : "")\(cents)" {
                input.press(character == "." ? .decimal : .digit(Int(String(character)) ?? 0))
            }
            #expect(input.minorUnits == whole * 100 + cents, "run \(run)")
        }
    }

    /// Delete undoes the last digit: typing then deleting leaves the amount as it was.
    @Test func deleteUndoesTheLastDigit() {
        var rng = SeededGenerator(seed: 3)
        for run in 0..<Self.runs {
            var input = AmountInput(fractionDigits: 2)
            for _ in 0..<Int.random(in: 0...8, using: &rng) {
                input.press(.digit(Int.random(in: 0...9, using: &rng)))
            }
            let before = input
            guard input.press(.digit(Int.random(in: 1...9, using: &rng))) else { continue }
            input.press(.delete)
            #expect(input.minorUnits == before.minorUnits, "run \(run): \(before.text)")
        }
    }

    /// Editing a payment opens the keypad on its amount; it must read back the same.
    @Test func editingStartsFromTheSavedAmount() {
        var rng = SeededGenerator(seed: 4)
        for run in 0..<Self.runs {
            let code = ["GBP", "JPY", "KWD", "USD"].randomElement(using: &rng) ?? "GBP"
            let money = Money(minorUnits: Int.random(in: 0...99_999_999, using: &rng), currencyCode: code)
            #expect(AmountInput(money: money).minorUnits == money.minorUnits, "run \(run): \(money)")
        }
    }

    // MARK: CSV export and import

    /// What we export, we can import: amount, direction, day and note survive,
    /// including notes with commas, quotes and (fixed here) line breaks.
    @Test func exportThenImportKeepsEveryPayment() throws {
        var rng = SeededGenerator(seed: 5)
        let card = Card(name: "Everyday", currencyCode: "GBP", tint: .violet, openingBalance: 0)
        for run in 0..<50 {
            let start = Date(timeIntervalSince1970: 1_790_000_000)
            let payments = (0..<Int.random(in: 1...20, using: &rng)).map { index in
                Payment(
                    kind: Bool.random(using: &rng) ? .moneyIn : .moneyOut,
                    amount: Money(minorUnits: Int.random(in: 1...9_999_999, using: &rng), currencyCode: "GBP"),
                    category: .other,
                    cardID: card.id,
                    note: randomNote(&rng),
                    date: start.addingTimeInterval(Double(index) * 86_400)
                )
            }
            let csv = CSVExporter.csv(payments: payments, cards: [card])
            let imported = try CSVImporter.parse(csv, fractionDigits: 2)
            #expect(imported.skippedLines == 0, "run \(run)")
            #expect(imported.rows.count == payments.count, "run \(run)")
            let sorted = payments.sorted { $0.date < $1.date }
            for (row, payment) in zip(imported.rows, sorted) {
                #expect(row.minorUnits == payment.amount.minorUnits, "run \(run)")
                #expect(row.isMoneyIn == (payment.kind == .moneyIn), "run \(run)")
                #expect(row.note == payment.note, "run \(run): \(payment.note.debugDescription)")
            }
        }
    }

    /// Our plain amount text reads back as the same amount, in every decimal count.
    @Test func plainAmountsReadBack() {
        var rng = SeededGenerator(seed: 6)
        for run in 0..<Self.runs {
            let code = ["JPY", "GBP", "KWD"].randomElement(using: &rng) ?? "GBP"
            let money = Money(minorUnits: Int.random(in: 0...999_999_999, using: &rng), currencyCode: code)
            let text = CSVExporter.plain(money)
            #expect(CSVImporter.parseAmount(text, fractionDigits: money.fractionDigits) == money.minorUnits, "run \(run): \(text)")
        }
    }

    /// One field escaped by the exporter splits back to exactly that field.
    @Test func escapedFieldsSplitBack() {
        var rng = SeededGenerator(seed: 7)
        for run in 0..<Self.runs {
            let fields = (0..<Int.random(in: 1...6, using: &rng)).map { _ in randomNote(&rng, allowsLineBreaks: false) }
            let line = fields.map(CSVExporter.escape).joined(separator: ",")
            #expect(CSVImporter.fields(of: line, delimiter: ",") == fields, "run \(run): \(line)")
        }
    }

    // MARK: Money rules

    /// Rounding the daily number: never more than half a minor unit per day off.
    @Test func dailyRoundingIsWithinHalfAUnit() {
        var rng = SeededGenerator(seed: 8)
        for run in 0..<Self.runs {
            let numerator = Int.random(in: -10_000_000...10_000_000, using: &rng)
            let days = Int.random(in: 1...62, using: &rng)
            let daily = AllowanceCalculator.divideRounded(numerator, by: days)
            #expect(abs(daily * days - numerator) * 2 <= days, "run \(run): \(numerator) ÷ \(days)")
        }
    }

    /// Spending today never changes today's number (only tomorrow's).
    /// Fixed earlier: paying a bill due today must not lower it either.
    @Test func spendingTodayDoesNotMoveTodaysNumber() {
        var rng = SeededGenerator(seed: 9)
        let fixture = MoneyFixture()
        for run in 0..<200 {
            let card = UUID()
            let before = fixture.randomPayments(&rng, card: card, days: -10 ... -1)
            let today = fixture.randomPayments(&rng, card: card, days: 0...0)
            let bills = fixture.randomBills(&rng)
            let without = AllowanceCalculator.compute(plan: fixture.plan(), payments: before, bills: bills, now: fixture.now, calendar: fixture.calendar)
            let with = AllowanceCalculator.compute(plan: fixture.plan(), payments: before + today, bills: bills, now: fixture.now, calendar: fixture.calendar)
            #expect(with.dailyAmount == without.dailyAmount, "run \(run)")

            let paid = bills.map { bill in
                var bill = bill
                if fixture.calendar.isDate(bill.dueDate, inSameDayAs: fixture.now) { bill.paidOn = fixture.now }
                return bill
            }
            let afterPaying = AllowanceCalculator.compute(plan: fixture.plan(), payments: before, bills: paid, now: fixture.now, calendar: fixture.calendar)
            #expect(afterPaying.dailyAmount == without.dailyAmount, "run \(run)")
        }
    }

    /// Plan's split: putting K aside lowers every day by K ÷ D (within rounding).
    @Test func puttingMoneyAsideLowersEachDayBySetAsideOverDays() {
        var rng = SeededGenerator(seed: 10)
        let fixture = MoneyFixture()
        for run in 0..<Self.runs {
            let setAside = Int.random(in: 0...100_000, using: &rng)
            var plan = fixture.plan()
            let base = AllowanceCalculator.compute(plan: plan, payments: [], bills: [], now: fixture.now, calendar: fixture.calendar)
            plan.setAside = setAside
            let saved = AllowanceCalculator.compute(plan: plan, payments: [], bills: [], now: fixture.now, calendar: fixture.calendar)
            let drop = base.dailyAmount - saved.dailyAmount
            #expect(abs(drop * base.daysLeft - setAside) <= base.daysLeft, "run \(run): K \(setAside)")
        }
    }

    /// The split handle: within 0...max, snapped to a step, and dragging further right never puts less aside.
    @Test func splitHandleStaysInRangeAndMovesOneWay() {
        var rng = SeededGenerator(seed: 11)
        for run in 0..<Self.runs {
            let limit = Int.random(in: 1...5_000_000, using: &rng)
            let bills = Int.random(in: 0...limit, using: &rng)
            let upper = Int.random(in: 0...max(0, limit - bills), using: &rng)
            let step = PlanSplit.step(limit: limit, currencyCode: "GBP")
            let track = CGFloat.random(in: 0...400, using: &rng)
            let start = Int.random(in: 0...max(0, upper), using: &rng)
            let dx1 = CGFloat.random(in: -600...600, using: &rng)
            let dx2 = dx1 + CGFloat.random(in: 0...200, using: &rng)
            let a = PlanSplit.setAside(from: start, dragged: dx1, track: track, room: limit - bills, max: upper, step: step)
            let b = PlanSplit.setAside(from: start, dragged: dx2, track: track, room: limit - bills, max: upper, step: step)
            #expect((0...max(0, upper)).contains(a), "run \(run)")
            #expect(a <= b, "run \(run)")
            #expect(a == upper || a % step == 0 || track == 0 || limit == bills, "run \(run)")
        }
    }

    /// The bar never overflows: bills, the Put aside slot and Free to spend fit the width,
    /// and the slot is at least its minimum even at £0.
    @Test func splitGeometryFitsTheBar() {
        var rng = SeededGenerator(seed: 21)
        for run in 0..<Self.runs {
            let limit = Int.random(in: 1...5_000_000, using: &rng)
            let bills = Int.random(in: 0...limit, using: &rng)
            let width = CGFloat.random(in: 100...500, using: &rng)
            let geometry = PlanSplit.Geometry(width: width, gap: 3, minSlot: 44, limit: limit, bills: bills)
            let saved = Int.random(in: 0...max(0, limit - bills), using: &rng)
            let slot = geometry.slotWidth(saved: saved)
            #expect(slot >= 44, "run \(run)")
            #expect(geometry.billsWidth + slot <= width - 6 + 0.001, "run \(run)")
            #expect(geometry.slotWidth(saved: 0) == 44, "run \(run)")
        }
    }

    /// Fixed in this round: balances are now added up in one pass for all cards.
    /// They must equal adding each card's payments one by one.
    @Test func cardBalancesMatchAPlainSum() {
        var rng = SeededGenerator(seed: 12)
        let fixture = MoneyFixture()
        for run in 0..<100 {
            let cards = (0..<Int.random(in: 1...4, using: &rng)).map { index in
                Card(name: "Card \(index)", currencyCode: "GBP", tint: .violet, openingBalance: Int.random(in: -10_000...100_000, using: &rng))
            }
            var payments: [Payment] = []
            for card in cards {
                payments += fixture.randomPayments(&rng, card: card.id, days: -10...0)
            }
            let store = MoneyStore(snapshot: MoneySnapshot(cards: cards, payments: payments.shuffled(using: &rng), bills: [], plan: fixture.plan(), checkItems: []), now: fixture.now, calendar: fixture.calendar)
            for card in cards {
                let expected = payments.filter { $0.cardID == card.id }.reduce(card.openingBalance) { total, payment in
                    payment.kind == .moneyIn ? total + payment.amount.minorUnits : total - payment.amount.minorUnits
                }
                #expect(store.balance(of: card).minorUnits == expected, "run \(run)")
            }
            // A change must show straight away, not a cached number.
            let extra = Payment(amount: Money(minorUnits: 1_234, currencyCode: "GBP"), category: .other, cardID: cards[0].id, date: fixture.now)
            let before = store.balance(of: cards[0]).minorUnits
            let dailyBefore = store.allowance
            store.payments.append(extra)
            #expect(store.balance(of: cards[0]).minorUnits == before - 1_234, "run \(run)")
            #expect(store.allowance.spentToday == dailyBefore.spentToday + 1_234, "run \(run)")
        }
    }

    // MARK: Counterexamples found, pinned

    @Test func hugeMultiplicationIsCappedNotWrapped() {
        var input = AmountInput(fractionDigits: 2)
        for _ in 0..<12 { input.press(.digit(9)) }
        input.press(.operation(.multiply))
        for _ in 0..<12 { input.press(.digit(9)) }
        #expect(input.minorUnits == input.maxMinorUnits)
        input.press(.operation(.add))
        for _ in 0..<12 { input.press(.digit(9)) }
        #expect(input.minorUnits == input.maxMinorUnits)
    }

    @Test func noteWithALineBreakSurvivesExportAndImport() throws {
        let card = Card(name: "Everyday", currencyCode: "GBP", tint: .violet, openingBalance: 0)
        let payment = Payment(amount: Money(minorUnits: 450, currencyCode: "GBP"), category: .other, cardID: card.id, note: "Coffee\nand cake", date: Date(timeIntervalSince1970: 1_790_000_000))
        let imported = try CSVImporter.parse(CSVExporter.csv(payments: [payment], cards: [card]), fractionDigits: 2)
        #expect(imported.rows.map(\.note) == ["Coffee\nand cake"])
        #expect(imported.skippedLines == 0)
    }

    @Test func strayQuoteMidFieldDoesNotSwallowTheFile() throws {
        let csv = """
        Date,Description,Amount
        2026-11-01,5" screen protector,-4.50
        2026-11-02,Lunch,-6.00
        """
        let imported = try CSVImporter.parse(csv, fractionDigits: 2)
        #expect(imported.rows.count == 2)
    }

    /// Fixed: a flat ₸10 step on a ₸660,000 plan made the split lag and stick.
    @Test func splitStepScalesWithThePlan() {
        #expect(PlanSplit.step(limit: 660_000, currencyCode: "KZT") == 5_000)
        #expect(PlanSplit.step(limit: 200_000, currencyCode: "GBP") == 2_000)
        #expect(PlanSplit.step(limit: 50, currencyCode: "GBP") == 100)
    }

    // MARK: Generators

    private func randomKey(_ rng: inout SeededGenerator) -> AmountInput.Key {
        switch Int.random(in: 0..<10, using: &rng) {
        case 0: .decimal
        case 1: .delete
        case 2: .operation([.add, .subtract, .multiply, .divide].randomElement(using: &rng) ?? .add)
        default: .digit(Int.random(in: 0...9, using: &rng))
        }
    }

    /// Notes as people (and Shortcuts) write them: words, commas, quotes, accents,
    /// sometimes a line break. Trimmed, as the app saves them.
    private func randomNote(_ rng: inout SeededGenerator, allowsLineBreaks: Bool = true) -> String {
        let pieces = ["Tesco", "coffee", ",", "\"large\"", "Café", "5\"", "a;b", "  ", "Pret A Manger", "₸"]
            + (allowsLineBreaks ? ["\n"] : [])
        let note = (0..<Int.random(in: 0...5, using: &rng)).compactMap { _ in pieces.randomElement(using: &rng) }.joined(separator: " ")
        return note.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

/// A fixed calendar, today and plan for the money-rule properties.
struct MoneyFixture {
    let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/London") ?? .gmt
        return calendar
    }()

    var now: Date {
        calendar.date(from: DateComponents(year: 2026, month: 11, day: 17, hour: 10)) ?? .now
    }

    func day(_ offset: Int, hour: Int = 12) -> Date {
        let start = calendar.startOfDay(for: now)
        let date = calendar.date(byAdding: .day, value: offset, to: start) ?? start
        return calendar.date(bySettingHour: hour, minute: 0, second: 0, of: date) ?? date
    }

    func plan() -> SpendingPlan {
        SpendingPlan(limit: Money(minorUnits: 200_000, currencyCode: "GBP"), start: day(-17, hour: 0), end: day(13, hour: 0))
    }

    func randomPayments(_ rng: inout SeededGenerator, card: Card.ID, days: ClosedRange<Int>) -> [Payment] {
        (0..<Int.random(in: 0...6, using: &rng)).map { _ in
            Payment(
                kind: Int.random(in: 0..<4, using: &rng) == 0 ? .moneyIn : .moneyOut,
                amount: Money(minorUnits: Int.random(in: 1...20_000, using: &rng), currencyCode: "GBP"),
                category: .groceries,
                cardID: card,
                date: day(Int.random(in: days, using: &rng), hour: Int.random(in: 0...23, using: &rng))
            )
        }
    }

    func randomBills(_ rng: inout SeededGenerator) -> [Bill] {
        (0..<Int.random(in: 0...4, using: &rng)).map { index in
            Bill(name: "Bill \(index)", amount: Money(minorUnits: Int.random(in: 100...60_000, using: &rng), currencyCode: "GBP"), dueDate: day(Int.random(in: 0...12, using: &rng)))
        }
    }
}

/// SplitMix64: small, fast, and the same sequence for the same seed on every run.
struct SeededGenerator: RandomNumberGenerator {
    private var state: UInt64

    init(seed: UInt64) {
        state = seed
    }

    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
}
