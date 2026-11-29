import Foundation

/// A repeating payment that is counted before it happens.
struct Bill: Identifiable, Hashable, Codable, Sendable {
    enum Repeat: String, CaseIterable, Codable, Hashable, Sendable {
        case weekly, everyTwoWeeks, monthly, everyThreeMonths, yearly
    }

    let id: UUID
    var name: String
    var amount: Money
    var dueDate: Date
    var repeats: Repeat
    /// When it was paid this period. `nil` means unpaid.
    var paidOn: Date?
    var systemImage: String

    init(
        id: UUID = UUID(),
        name: String,
        amount: Money,
        dueDate: Date,
        repeats: Repeat = .monthly,
        paidOn: Date? = nil,
        systemImage: String = "doc.text"
    ) {
        self.id = id
        self.name = name
        self.amount = amount
        self.dueDate = dueDate
        self.repeats = repeats
        self.paidOn = paidOn
        self.systemImage = systemImage
    }

    var isPaid: Bool { paidOn != nil }
}
