import Foundation
import Observation

/// Draft of a card being created or edited. The preview tile reads it live.
@MainActor
@Observable
final class CardEditorModel {
    var name: String
    var currencyCode: String
    var tint: Card.Tint
    var lastFour: String {
        didSet {
            let digits = String(lastFour.filter(\.isNumber).prefix(4))
            if digits != lastFour { lastFour = digits }
        }
    }
    var openingBalance: Decimal?
    /// Whether the daily number is shared out from this card.
    var isSpendable: Bool
    let editingID: Card.ID?
    private let draftID = UUID()

    init(card: Card?, defaultCurrency: String) {
        name = card?.name ?? ""
        currencyCode = card?.currencyCode ?? defaultCurrency
        tint = card?.tint ?? .violet
        lastFour = card?.lastFour ?? ""
        isSpendable = card?.isSpendable ?? true
        editingID = card?.id
        if let card {
            openingBalance = Money(minorUnits: card.openingBalance, currencyCode: card.currencyCode).decimalValue
        }
    }

    var isEditing: Bool { editingID != nil }

    var trimmedName: String { name.trimmingCharacters(in: .whitespaces) }

    var canSave: Bool { !trimmedName.isEmpty && checkedOpeningBalance != nil }

    private var checkedOpeningBalance: Money? {
        Money.checked(major: openingBalance ?? 0, currencyCode: currencyCode)
    }

    var openingMinorUnits: Int {
        checkedOpeningBalance?.minorUnits ?? 0
    }

    /// What the live preview shows while typing.
    func preview(balance: Money?) -> CardSummary {
        CardSummary(
            id: .card(editingID ?? draftID),
            name: trimmedName.isEmpty ? AppLanguage.localized("Card name") : trimmedName,
            balance: balance ?? Money(minorUnits: openingMinorUnits, currencyCode: currencyCode),
            tint: tint,
            lastFour: lastFour.count == 4 ? lastFour : nil,
            caption: isSpendable ? nil : AppLanguage.localized("Tracked, not spent from")
        )
    }

    func makeCard(existing: Card? = nil) -> Card {
        var card = Card(
            id: editingID ?? UUID(),
            name: trimmedName,
            currencyCode: currencyCode,
            tint: tint,
            lastFour: lastFour.count == 4 ? lastFour : nil,
            openingBalance: openingMinorUnits,
            isSpendable: isSpendable
        )
        if let existing {
            if existing.currencyCode == currencyCode { card.openingBalance = existing.openingBalance }
            card.balanceAdjustments = existing.balanceAdjustments
        }
        return card
    }
}
