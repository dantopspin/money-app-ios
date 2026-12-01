import Foundation
import Observation

/// State for the Add sheet. Logic lives here so it can be tested without views.
@MainActor
@Observable
final class AddPaymentModel {
    var kind: Payment.Kind
    var input: AmountInput
    var category: SpendCategory
    /// What money in was: pay, a refund, a gift. Kept apart so switching back and
    /// forth between Expense and Income doesn't lose either choice.
    var incomeCategory: SpendCategory
    /// Picked from the note (a past payment with the same note). Marked on its chip.
    private(set) var suggestedCategory: SpendCategory?
    var cardID: Card.ID?
    var destinationCardID: Card.ID?
    var receivedMajor: Decimal?
    var note: String
    var date: Date
    /// Set when editing an existing payment (or fixing a caught one).
    let editingID: UUID?
    let billID: Bill.ID?
    /// Bumped on every accepted key, for a light haptic.
    private(set) var keyTicks = 0
    /// Bumped when a key is refused, for an error haptic.
    private(set) var refusedTicks = 0

    init(editing payment: Payment?, currencyCode: String) {
        kind = payment?.kind ?? .moneyOut
        input = payment.map { AmountInput(money: $0.amount) } ?? AmountInput(fractionDigits: CurrencyInfo.fractionDigits(for: currencyCode))
        category = payment.flatMap { saved -> SpendCategory? in saved.kind == .moneyIn ? nil : saved.category } ?? .groceries
        incomeCategory = payment.flatMap { saved -> SpendCategory? in saved.kind == .moneyIn ? saved.category : nil } ?? .income
        cardID = payment?.cardID
        destinationCardID = payment?.destinationCardID
        receivedMajor = payment?.destinationAmount?.decimalValue
        note = payment?.note ?? ""
        date = payment?.date ?? .now
        editingID = payment?.id
        billID = payment?.billID
    }

    var isEditing: Bool { editingID != nil }

    var canSave: Bool { !input.isEmpty && cardID != nil }

    func press(_ key: AmountInput.Key) {
        if input.press(key) {
            keyTicks += 1
        } else {
            refusedTicks += 1
        }
    }

    /// Picks "what for" from the note when it matches a past payment's note.
    func suggestCategory(from payments: [Payment]) {
        let trimmed = note.trimmingCharacters(in: .whitespaces)
        suggestedCategory = nil
        guard !trimmed.isEmpty, !isEditing else { return }
        guard let match = payments.filter({ $0.kind == kind && $0.note.localizedStandardContains(trimmed) }).max(by: { $0.date < $1.date }) else { return }
        if match.kind == .moneyIn {
            incomeCategory = match.category
        } else {
            category = match.category
        }
        suggestedCategory = match.category
    }

    /// Cards can have their own currency. When the picked card's currency has
    /// different decimals (JPY vs GBP), start the amount again rather than misread it.
    func matchCurrency(_ code: String) {
        let digits = CurrencyInfo.fractionDigits(for: code)
        guard digits != input.fractionDigits else { return }
        input = AmountInput(fractionDigits: digits)
    }

    func makePayment(currencyCode: String, destinationCurrency: String? = nil) -> Payment? {
        guard canSave, let cardID else { return nil }
        let amount = Money(minorUnits: input.minorUnits, currencyCode: currencyCode)
        var destinationAmount: Money?
        if kind == .move {
            guard let destinationCardID, destinationCardID != cardID, let destinationCurrency else { return nil }
            if destinationCurrency == currencyCode { destinationAmount = amount }
            else {
                guard let receivedMajor, let received = Money.checked(major: receivedMajor, currencyCode: destinationCurrency), received.minorUnits > 0 else { return nil }
                destinationAmount = received
            }
        }
        return Payment(
            id: editingID ?? UUID(),
            kind: kind,
            amount: amount,
            category: kind == .moneyIn ? incomeCategory : category,
            cardID: cardID,
            note: note.trimmingCharacters(in: .whitespaces),
            date: date,
            billID: billID,
            destinationCardID: kind == .move ? destinationCardID : nil,
            destinationAmount: destinationAmount
        )
    }
}
