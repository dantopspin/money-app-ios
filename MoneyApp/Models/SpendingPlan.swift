import Foundation

/// One plan per month (or per pay period).
struct SpendingPlan: Hashable, Codable, Sendable {
    /// L: this period's plan.
    var limit: Money
    /// First day of the period.
    var start: Date
    /// The day the next period starts (exclusive), usually payday.
    var end: Date
    /// "What for" limits, in the plan's currency.
    var categoryLimits: [SpendCategory: Int]
    /// Money put aside before payday, in minor units of the plan currency. It comes
    /// out of every day's number. Optional so plans saved before it existed still load.
    var setAside: Int?

    init(limit: Money, start: Date, end: Date, categoryLimits: [SpendCategory: Int] = [:]) {
        self.limit = limit
        self.start = start
        self.end = end
        self.categoryLimits = categoryLimits
    }

    var currencyCode: String { limit.currencyCode }

    /// What the daily number is shared out from: the plan less what's put aside.
    var spendable: Int { limit.minorUnits - (setAside ?? 0) }

    func contains(_ date: Date) -> Bool {
        date >= start && date < end
    }
}
