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
        let incomeCutoff = calendar.date(byAdding: .day, value: 1, to: today) ?? now
        var rolls = 0

        while today >= calendar.startOfDay(for: plan.end), rolls < maxCyclesPerRoll {
            rolls += 1
            let closing = plan
            let nextStart = calendar.startOfDay(for: closing.end)
            let rhythm = closing.rhythm ?? PayRhythm.inferred(fromDays: closing.days(calendar: calendar))
            let anchor = rhythm == .monthly ? closing.resolvedMonthlyAnchor(calendar: calendar) : nil
            let nextEnd = rhythm.nextPayday(
                after: nextStart,
                lastCycleDays: closing.days(calendar: calendar),
                calendar: calendar,
                monthlyAnchorDay: anchor
            )

            guard nextEnd > nextStart else { break }
            bills = materialize(bills, before: closing.end, calendar: calendar)
            var summaryPlan = closing
            if nextStart > closing.start, nextStart < closing.end {
                summaryPlan.end = nextStart
            }
            if let finalLimit = limit(for: summaryPlan, payments: payments, cards: cards, incomeBefore: nextStart) {
                summaryPlan.limit = finalLimit
            }
            archived.append(summary(of: summaryPlan, payments: payments, bills: bills))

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
            plan.monthlyAnchorDay = anchor
            plan.cycleOpeningCash = opening
            plan.limit = Money(minorUnits: opening, currencyCode: closing.currencyCode)
            // Money put aside belongs to the cycle that held it.
            plan.setAside = nil
            let previousIncome = payments.filter { closing.contains($0.date) && $0.kind == .moneyIn && !$0.isConversionPending(planCurrency: closing.currencyCode) }.sum
            plan.pendingPaydayIncome = previousIncome > 0 ? Money(minorUnits: previousIncome, currencyCode: closing.currencyCode) : nil
            // Include income in each intermediate cycle before archiving it.
            if let derived = limit(for: plan, payments: payments, cards: cards, incomeBefore: incomeCutoff) { plan.limit = derived }
        }

        return archived.isEmpty ? nil : Result(plan: plan, bills: materialize(bills, before: plan.end, calendar: calendar), archived: archived)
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
            billsPaid: due.count { $0.paidOn.map { $0 < plan.end } == true },
            billsDue: due.count
        )
    }

    /// Materialize independent obligations, retaining paid and overdue history.
    /// Generate from the original anchor rather than repeatedly adding a month
    /// to a shortened February date. Keep one upcoming occurrence beyond the horizon.
    static func materialize(_ bills: [Bill], before end: Date, calendar: Calendar, skippingPaidDays: [UUID: Set<Date>] = [:]) -> [Bill] {
        var result = bills
        for group in Dictionary(grouping: bills, by: \.recurringID).values {
            guard !group.contains(where: { $0.seriesClosed == true }), var latest = group.max(by: { $0.dueDate < $1.dueDate }) else { continue }
            let anchor = latest.scheduleAnchor ?? latest.dueDate
            var index = latest.occurrenceIndex ?? 0
            let series = latest.recurringID
            for _ in 0..<maxCyclesPerRoll {
                let skipped = skippingPaidDays[series]?.contains(calendar.startOfDay(for: latest.dueDate)) == true
                guard (latest.dueDate < end || skipped), index < Int.max / 14 - 1 else { break }
                index += 1
                let components: DateComponents = switch latest.repeats {
                case .weekly: DateComponents(day: index * 7)
                case .everyTwoWeeks: DateComponents(day: index * 14)
                case .monthly: DateComponents(month: index)
                case .everyThreeMonths: DateComponents(month: index * 3)
                case .yearly: DateComponents(year: index)
                }
                guard let due = calendar.date(byAdding: components, to: anchor), due > latest.dueDate else { break }
                var next = Bill(name: latest.name, amount: latest.amount, dueDate: due, repeats: latest.repeats, systemImage: latest.systemImage, category: latest.category, isSubscription: latest.isSubscription)
                next.subscriptionLineageID = latest.subscriptionLineageID
                next.planValuation = latest.planValuation
                next.seriesID = series
                next.scheduleAnchor = anchor
                next.occurrenceIndex = index
                result.append(next)
                latest = next
            }
        }
        return result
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
        for card in cards where card.isActive && card.isSpendable {
            let balance = Money(
                minorUnits: card.openingBalance.addingClamped(movements[card.id] ?? 0).addingClamped((card.balanceAdjustments ?? []).filter { $0.date < date }.map { $0.delta.minorUnits }.clampedSum),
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
    static func limit(for plan: SpendingPlan, payments: [Payment], cards: [Card], incomeBefore cutoff: Date = .distantFuture) -> Money? {
        guard let opening = plan.cycleOpeningCash else { return nil }
        let spendableIDs = Set(cards.filter { $0.isActive && $0.isSpendable }.map(\.id))
        let arrived = payments
            .filter { plan.contains($0.date) && $0.date < cutoff && $0.kind == .moneyIn && spendableIDs.contains($0.cardID) }
            .map(\.planAmount.minorUnits)
            .clampedSum
        // Transfers within the same spendability class do not change the budget.
        // Across the boundary they change the available pool, not income or expenses.
        let transfers = payments.filter { plan.contains($0.date) && $0.date < cutoff && $0.kind == .move }
        let adjustment = transfers.reduce(0) { total, payment in
            guard let destination = payment.destinationCardID, payment.destinationAmount != nil,
                  payment.planAmount.currencyCode == plan.currencyCode else { return total }
            let sourceSpendable = spendableIDs.contains(payment.cardID)
            let destinationSpendable = spendableIDs.contains(destination)
            if sourceSpendable == destinationSpendable { return total }
            let receivedValue = payment.destinationPlanAmount ?? payment.planAmount
            guard receivedValue.currencyCode == plan.currencyCode else { return total }
            return sourceSpendable ? total.subtractingClamped(payment.planAmount.minorUnits) : total.addingClamped(receivedValue.minorUnits)
        }
        let corrections = cards.filter { $0.isActive && $0.isSpendable }.flatMap { $0.balanceAdjustments ?? [] }.filter { plan.contains($0.date) && $0.date < cutoff }.compactMap { $0.planDelta }.filter { $0.currencyCode == plan.currencyCode }.map(\.minorUnits).clampedSum
        return Money(minorUnits: max(0, opening.addingClamped(arrived).addingClamped(adjustment).addingClamped(corrections)), currencyCode: plan.currencyCode)
    }
}
