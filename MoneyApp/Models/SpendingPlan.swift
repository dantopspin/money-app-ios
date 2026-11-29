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

    init(limit: Money, start: Date, end: Date, categoryLimits: [SpendCategory: Int] = [:]) {
        self.limit = limit
        self.start = start
        self.end = end
        self.categoryLimits = categoryLimits
    }

    var currencyCode: String { limit.currencyCode }

    func contains(_ date: Date) -> Bool {
        date >= start && date < end
    }
}
