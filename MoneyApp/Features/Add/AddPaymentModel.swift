import Foundation
import Observation

/// State for the Add sheet. Logic lives here so it can be tested without views.
@MainActor
@Observable
final class AddPaymentModel {
    var kind: Payment.Kind
    var input: AmountInput
    var category: SpendCategory
    var cardID: Card.ID?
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
        category = payment?.category ?? .groceries
        cardID = payment?.cardID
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
        guard !trimmed.isEmpty, !isEditing else { return }
        if let match = payments.last(where: { $0.note.localizedStandardContains(trimmed) }) {
            category = match.category
        }
    }

    func makePayment(currencyCode: String) -> Payment? {
        guard canSave, let cardID else { return nil }
        let amount = Money(minorUnits: input.minorUnits, currencyCode: currencyCode)
        return Payment(
            id: editingID ?? UUID(),
            kind: kind,
            amount: amount,
            category: kind == .moneyIn ? .income : category,
            cardID: cardID,
            note: note.trimmingCharacters(in: .whitespaces),
            date: date,
            billID: billID
        )
    }
}
