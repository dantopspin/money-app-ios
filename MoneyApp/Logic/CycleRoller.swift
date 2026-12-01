import Foundation

/// Moves the plan on when payday passes.
///
/// A pay period is a cycle, not a one-off. When `plan.end` arrives the cycle closes,
/// a summary of it is kept, every repeating bill moves to its next due date with its
/// paid mark cleared, and the next cycle opens with the spendable cash that is
/// actually there — so the daily number keeps being true without anyone maintaining it.
///
/// It loops, so a phone left closed across three paydays catches up in one go.
enum CycleRoller {
    struct Result: Equatable {
        var plan: SpendingPlan
        var bills: [Bill]
        /// Oldest first. One per cycle that closed.
        var archived: [CycleSummary]
    }

    /// A cycle can only be this many days long. Guards against a plan whose dates
    /// were saved wrong making the loop run for ever.
    static let maxCyclesPerRoll = 400

    /// Rolls `plan` forward until it contains `now`. `nil` when payday has not passed.
    static func roll(
        plan: SpendingPlan,
        bills: [Bill],
        payments: [Payment],
        cards: [Card],
        now: Date,
        calendar: Calendar,
        convert: (Money) -> Money? = { _ in nil }
    ) -> Result? {
        let today = calendar.startOfDay(for: now)
        guard today >= calendar.startOfDay(for: plan.end) else { return nil }

        var plan = plan
        var bills = bills
        var archived: [CycleSummary] = []
        var rolls = 0

        while today >= calendar.startOfDay(for: plan.end), rolls < maxCyclesPerRoll {
            rolls += 1
            let closing = plan
            let nextStart = closing.end
            let rhythm = closing.rhythm ?? PayRhythm.inferred(fromDays: closing.days(calendar: calendar))
            let nextEnd = rhythm.nextPayday(
                after: nextStart,
                lastCycleDays: closing.days(calendar: calendar),
                calendar: calendar
            )

            guard nextEnd > nextStart else { break }
            archived.append(summary(of: closing, payments: payments, bills: bills))
            bills = advanced(bills, to: nextStart, calendar: calendar)

            let opening = spendableCash(
                at: nextStart,
                cards: cards,
                payments: payments,
                currencyCode: closing.currencyCode,
                convert: convert
            )

            plan.start = nextStart
            plan.end = nextEnd
            plan.rhythm = rhythm
            plan.cycleOpeningCash = opening
            plan.limit = Money(minorUnits: opening, currencyCode: closing.currencyCode)
            // Money put aside belongs to the cycle that held it.
            plan.setAside = nil
            // Include income in each intermediate cycle before archiving it.
            if let derived = limit(for: plan, payments: payments, cards: cards) { plan.limit = derived }
        }

        return archived.isEmpty ? nil : Result(plan: plan, bills: bills, archived: archived)
    }

    /// How the cycle that is closing went.
    static func summary(of plan: SpendingPlan, payments: [Payment], bills: [Bill]) -> CycleSummary {
        let spent = payments.filter { plan.contains($0.date) && $0.isSpending }.sum
        let due = bills.filter { plan.contains($0.dueDate) }
        return CycleSummary(
            start: plan.start,
            end: plan.end,
            limit: plan.limit,
            spent: Money(minorUnits: spent, currencyCode: plan.currencyCode),
            billsPaid: due.count(where: \.isPaid),
            billsDue: due.count
        )
    }

    /// Every bill left behind by the new cycle start moves to its next due date and
    /// is unpaid again. A bill already due on or after the start keeps its paid mark.
    static func advanced(_ bills: [Bill], to cycleStart: Date, calendar: Calendar) -> [Bill] {
        bills.map { bill in
            guard bill.dueDate < cycleStart else { return bill }
            var bill = bill
            var steps = 0
            while bill.dueDate < cycleStart, steps < maxCyclesPerRoll {
                let next = nextDueDate(after: bill.dueDate, repeats: bill.repeats, calendar: calendar)
                guard next > bill.dueDate else { break }
                bill.dueDate = next
                steps += 1
            }
            bill.paidOn = nil
            return bill
        }
    }

    static func nextDueDate(after date: Date, repeats: Bill.Repeat, calendar: Calendar) -> Date {
        let components: DateComponents = switch repeats {
        case .weekly: DateComponents(day: 7)
        case .everyTwoWeeks: DateComponents(day: 14)
        case .monthly: DateComponents(month: 1)
        case .everyThreeMonths: DateComponents(month: 3)
        case .yearly: DateComponents(year: 1)
        }
        return calendar.date(byAdding: components, to: date) ?? date
    }

    /// Money that can actually be spent, in the plan's currency, as it stood at `date`.
    ///
    /// Only cards marked spendable count: a credit card or a savings pot is tracked
    /// but is not money to live on. A card in another currency needs a rate; without
    /// one it is left out rather than guessed at.
    static func spendableCash(
        at date: Date,
        cards: [Card],
        payments: [Payment],
        currencyCode: String,
        convert: (Money) -> Money?
    ) -> Int {
        var movements: [Card.ID: Int] = [:]
        for payment in payments where payment.date < date {
            payment.accumulateMovements(into: &movements)
        }
        var total = 0
        for card in cards where card.isSpendable {
            let balance = Money(
                minorUnits: card.openingBalance.addingClamped(movements[card.id] ?? 0),
                currencyCode: card.currencyCode
            )
            let inPlanCurrency = card.currencyCode == currencyCode ? balance : convert(balance)
            guard let inPlanCurrency else { continue }
            total = total.addingClamped(inPlanCurrency.minorUnits)
        }
        // Overdrawn is not a negative plan: it is no money to share out.
        return max(0, total)
    }

    /// L for a cycle in progress: the cash it opened with, plus money that has
    /// arrived since. Income mid-cycle raises the daily number instead of being
    /// counted only on the card.
    static func limit(for plan: SpendingPlan, payments: [Payment], cards: [Card]) -> Money? {
        guard let opening = plan.cycleOpeningCash else { return nil }
        let spendableIDs = Set(cards.filter(\.isSpendable).map(\.id))
        let arrived = payments
            .filter { plan.contains($0.date) && $0.kind == .moneyIn && spendableIDs.contains($0.cardID) }
            .map(\.planAmount.minorUnits)
            .clampedSum
        // Transfers within the same spendability class do not change the budget.
        // Across the boundary they change the available pool, not income or expenses.
        let transfers = payments.filter { plan.contains($0.date) && $0.kind == .move }
        let adjustment = transfers.reduce(0) { total, payment in
            guard let destination = payment.destinationCardID, payment.destinationAmount != nil,
                  payment.planAmount.currencyCode == plan.currencyCode else { return total }
            let sourceSpendable = spendableIDs.contains(payment.cardID)
            let destinationSpendable = spendableIDs.contains(destination)
            if sourceSpendable == destinationSpendable { return total }
            return sourceSpendable ? total.subtractingClamped(payment.planAmount.minorUnits) : total.addingClamped(payment.planAmount.minorUnits)
        }
        return Money(minorUnits: max(0, opening.addingClamped(arrived).addingClamped(adjustment)), currencyCode: plan.currencyCode)
    }
}
