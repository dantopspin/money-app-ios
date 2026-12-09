import Foundation

/// A repeating payment that is counted before it happens.
struct Bill: Identifiable, Hashable, Codable, Sendable {
    enum Repeat: String, CaseIterable, Codable, Hashable, Sendable {
        case weekly, everyTwoWeeks, monthly, everyThreeMonths, yearly

        var title: LocalizedStringResource {
            switch self {
            case .weekly: "Every week"
            case .everyTwoWeeks: "Every 2 weeks"
            case .monthly: "Every month"
            case .everyThreeMonths: "Every 3 months"
            case .yearly: "Every year"
            }
        }
    }

    let id: UUID
    var name: String
    var amount: Money
    var dueDate: Date
    var repeats: Repeat
    /// When it was paid this period. `nil` means unpaid.
    var paidOn: Date?
    var systemImage: String
    /// Nil is the legacy built-in Bills category.
    var category: SpendCategory?
    /// Stable series identity and original calendar anchor; legacy bills seed their own series.
    var seriesID: UUID?
    var scheduleAnchor: Date?
    var occurrenceIndex: Int?
    /// A closed series retains its historical obligations but generates no more.
    var seriesClosed: Bool?
    /// Explicit opt-in; ordinary and legacy bills remain ordinary bills.
    var isSubscription: Bool?
    /// Stable identity across prospective schedule edits. Nil for legacy records.
    var subscriptionLineageID: UUID?

    init(
        id: UUID = UUID(),
        name: String,
        amount: Money,
        dueDate: Date,
        repeats: Repeat = .monthly,
        paidOn: Date? = nil,
        systemImage: String = "doc.text",
        category: SpendCategory? = nil,
        isSubscription: Bool? = nil
    ) {
        self.id = id
        self.name = name
        self.amount = amount
        self.dueDate = dueDate
        self.repeats = repeats
        self.paidOn = paidOn
        self.systemImage = systemImage
        self.category = category
        self.isSubscription = isSubscription
    }

    /// Frozen estimate for the obligation, in the plan currency.
    /// Original units remain authoritative for settlement.
    var planValuation: Money?

    func reservedUnits(in currency: String, rates: RateTable? = nil, unresolvedHold: Int = Int.max) -> Int {
        if amount.currencyCode == currency { return amount.minorUnits }
        if let planValuation, planValuation.currencyCode == currency { return planValuation.minorUnits }
        if let converted = rates?.convert(amount, to: currency) { return converted.minorUnits }
        // No dimensionally valid conversion: reserve the available budget, not a guessed rate.
        return max(0, unresolvedHold)
    }

    /// In another currency with no value in the plan's: its valuation is unresolved.
    func isValuationPending(planCurrency: String) -> Bool {
        amount.currencyCode != planCurrency && planValuation?.currencyCode != planCurrency
    }

    var isPaid: Bool { paidOn != nil }
    var recurringID: UUID { seriesID ?? id }
    var subscriptionIdentity: UUID { subscriptionLineageID ?? recurringID }
}
