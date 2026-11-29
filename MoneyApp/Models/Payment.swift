import Foundation

struct Payment: Identifiable, Hashable, Codable, Sendable {
    enum Kind: String, CaseIterable, Codable, Hashable, Identifiable, Sendable {
        case moneyOut
        case moneyIn
        /// Moving money between your own cards is never money in or out.
        case move

        var id: Self { self }

        var title: LocalizedStringResource {
            switch self {
            case .moneyOut: "Money out"
            case .moneyIn: "Money in"
            case .move: "Move money"
            }
        }
    }

    let id: UUID
    var kind: Kind
    /// The original amount and currency, as entered.
    var amount: Money
    /// The amount in the plan's currency at the rate on the payment's date,
    /// so past months never change. Equal to `amount` for same-currency payments.
    var planAmount: Money
    var category: SpendCategory
    var cardID: Card.ID
    var note: String
    var date: Date
    /// Set when this payment pays a bill.
    var billID: Bill.ID?
    /// Plan-currency units per 1 unit of `amount`, fixed when the payment was saved.
    /// `nil` for same-currency payments, or while waiting for rates (see `isConversionPending`).
    var planRate: Decimal?
    /// Who added it in a shared plan. `nil` means you.
    var addedBy: String?

    init(
        id: UUID = UUID(),
        kind: Kind = .moneyOut,
        amount: Money,
        planAmount: Money? = nil,
        category: SpendCategory,
        cardID: Card.ID,
        note: String = "",
        date: Date = .now,
        billID: Bill.ID? = nil
    ) {
        self.id = id
        self.kind = kind
        self.amount = amount
        self.planAmount = planAmount ?? amount
        self.category = category
        self.cardID = cardID
        self.note = note
        self.date = date
        self.billID = billID
    }

    /// Another currency with no rate yet: counted as 0 until rates arrive, and the
    /// Today screen says so rather than guessing.
    func isConversionPending(planCurrency: String) -> Bool {
        amount.currencyCode != planCurrency && planRate == nil
    }

    /// Counted spending: money out of any kind, bills included.
    var isSpending: Bool { kind == .moneyOut }

    /// Everyday spending: money out not linked to a bill.
    var isEveryday: Bool { kind == .moneyOut && billID == nil }

    /// What to show as the row title.
    var displayTitle: String {
        note.isEmpty ? String(localized: category.title) : note
    }
}
