import Foundation

/// A scheduled expected recurring income (salary, freelance retainer, allowance).
/// Never counts as spendable money until explicitly confirmed as received.
struct RecurringIncome: Identifiable, Hashable, Codable, Sendable {
    let id: UUID
    var name: String
    var amount: Money
    var cardID: Card.ID
    var category: SpendCategory
    var repeats: Bill.Repeat
    var nextExpectedDate: Date
    var isActive: Bool
    var lastConfirmedDate: Date?

    init(
        id: UUID = UUID(),
        name: String,
        amount: Money,
        cardID: Card.ID,
        category: SpendCategory = .income,
        repeats: Bill.Repeat = .monthly,
        nextExpectedDate: Date,
        isActive: Bool = true,
        lastConfirmedDate: Date? = nil
    ) {
        self.id = id
        self.name = name
        self.amount = amount
        self.cardID = cardID
        self.category = category
        self.repeats = repeats
        self.nextExpectedDate = nextExpectedDate
        self.isActive = isActive
        self.lastConfirmedDate = lastConfirmedDate
    }

    func nextDate(after date: Date, calendar: Calendar) -> Date {
        CycleRoller.nextDueDate(after: date, repeats: repeats, calendar: calendar)
    }
}
