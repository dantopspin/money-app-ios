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
    /// Both legs of a transfer live in one record. Nil denotes a legacy one-sided move.
    var destinationCardID: Card.ID?
    var destinationAmount: Money?
    /// Frozen plan-currency valuation of the credited leg, not an inferred exchange amount.
    var destinationPlanAmount: Money?
    var destinationPlanRate: Decimal?
    var note: String
    var date: Date
    /// Set when this payment pays a bill.
    var billID: Bill.ID?
    /// Plan-currency units per 1 unit of `amount`, fixed when the payment was saved.
    /// `nil` for same-currency payments, or while waiting for rates (see `isConversionPending`).
    var planRate: Decimal?
    /// Who added it in a shared plan. `nil` means you.
    var addedBy: String?
    /// Local private attachment filename stored in `AttachmentStore` (never inline blob).
    var attachmentFilename: String? = nil

    /// Kind-specific typed payload eliminating contradictory transfer/bill/income combinations.
    enum Payload: Equatable, Hashable, Sendable {
        case expense(billID: Bill.ID?)
        case income
        case transfer(destinationCardID: Card.ID, destinationAmount: Money, destinationPlanAmount: Money?, destinationPlanRate: Decimal?)
        case legacyOneSidedTransfer

        var kind: Kind {
            switch self {
            case .expense: .moneyOut
            case .income: .moneyIn
            case .transfer, .legacyOneSidedTransfer: .move
            }
        }
    }

    /// Typed view of this payment's kind-specific payload.
    var payload: Payload {
        switch kind {
        case .moneyOut:
            .expense(billID: billID)
        case .moneyIn:
            .income
        case .move:
            if let destinationCardID, let destinationAmount {
                .transfer(
                    destinationCardID: destinationCardID,
                    destinationAmount: destinationAmount,
                    destinationPlanAmount: destinationPlanAmount,
                    destinationPlanRate: destinationPlanRate
                )
            } else {
                .legacyOneSidedTransfer
            }
        }
    }

    init(
        id: UUID = UUID(),
        payload: Payload,
        amount: Money,
        planAmount: Money? = nil,
        category: SpendCategory,
        cardID: Card.ID,
        note: String = "",
        date: Date = .now
    ) {
        self.id = id
        self.kind = payload.kind
        self.amount = amount
        self.planAmount = planAmount ?? amount
        self.category = category
        self.cardID = cardID
        self.note = note
        self.date = date
        switch payload {
        case .expense(let billID):
            self.billID = billID
            self.destinationCardID = nil
            self.destinationAmount = nil
            self.destinationPlanAmount = nil
            self.destinationPlanRate = nil
        case .income, .legacyOneSidedTransfer:
            self.billID = nil
            self.destinationCardID = nil
            self.destinationAmount = nil
            self.destinationPlanAmount = nil
            self.destinationPlanRate = nil
        case .transfer(let destCardID, let destAmount, let destPlanAmount, let destPlanRate):
            self.billID = nil
            self.destinationCardID = destCardID
            self.destinationAmount = destAmount
            self.destinationPlanAmount = destPlanAmount
            self.destinationPlanRate = destPlanRate
        }
    }

    init(
        id: UUID = UUID(),
        kind: Kind = .moneyOut,
        amount: Money,
        planAmount: Money? = nil,
        category: SpendCategory,
        cardID: Card.ID,
        note: String = "",
        date: Date = .now,
        billID: Bill.ID? = nil,
        destinationCardID: Card.ID? = nil,
        destinationAmount: Money? = nil
    ) {
        self.id = id
        self.kind = kind
        self.amount = amount
        self.planAmount = planAmount ?? amount
        self.category = category
        self.cardID = cardID
        self.note = note
        self.date = date
        self.billID = kind == .moneyOut ? billID : nil
        self.destinationCardID = kind == .move ? destinationCardID : nil
        self.destinationAmount = kind == .move ? destinationAmount : nil
    }

    func touchesCard(_ id: Card.ID) -> Bool {
        cardID == id || (kind == .move && destinationCardID == id)
    }

    /// Apply both legs to the same ledger pass. Legacy records retain their original behavior.
    func accumulateMovements(into totals: inout [Card.ID: Int]) {
        let source = totals[cardID] ?? 0
        totals[cardID] = kind == .moneyIn ? source.addingClamped(amount.minorUnits) : source.subtractingClamped(amount.minorUnits)
        if kind == .move, let destinationCardID, let destinationAmount {
            totals[destinationCardID] = (totals[destinationCardID] ?? 0).addingClamped(destinationAmount.minorUnits)
        }
    }

    func movement(on account: Card.ID) -> Int {
        if cardID == account {
            return kind == .moneyIn ? amount.minorUnits : 0.subtractingClamped(amount.minorUnits)
        }
        if kind == .move, destinationCardID == account { return destinationAmount?.minorUnits ?? 0 }
        return 0
    }

    /// Another currency with no frozen rate yet. Allowance calculation holds funds until valued.
    func isConversionPending(planCurrency: String) -> Bool {
        kind != .move && amount.currencyCode != planCurrency && planRate == nil
    }

    func allowanceUnits(in currency: String, rates: RateTable?, unresolvedHold: Int) -> Int {
        if amount.currencyCode == currency { return amount.minorUnits }
        if !isConversionPending(planCurrency: currency), planAmount.currencyCode == currency { return planAmount.minorUnits }
        return rates?.convert(amount, to: currency)?.minorUnits ?? max(0, unresolvedHold)
    }

    /// Counted spending: money out of any kind, bills included.
    var isSpending: Bool { kind == .moneyOut }

    /// Everyday spending: money out not linked to a bill.
    var isEveryday: Bool { kind == .moneyOut && billID == nil }

    /// What to show as the row title.
    var displayTitle: String {
        note.isEmpty ? AppLanguage.localized(kind == .move ? kind.title : category.title) : note
    }
}
