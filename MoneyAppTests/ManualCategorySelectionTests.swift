import Foundation
import Testing
@testable import MoneyApp

@MainActor
struct ManualCategorySelectionTests {
    private func payment(kind: Payment.Kind, category: SpendCategory) -> Payment {
        Payment(kind: kind, amount: Money(minorUnits: 100, currencyCode: "GBP"),
                category: category, cardID: UUID(), note: "Coffee")
    }

    @Test func automaticSuggestionStillWorks() {
        let draft = AddPaymentModel(editing: nil, currencyCode: "GBP")
        draft.note = "Coffee"
        draft.suggestCategory(from: [payment(kind: .moneyOut, category: .eatingOut)])
        #expect(draft.category == .eatingOut)
        #expect(draft.suggestedCategory == .eatingOut)
        draft.kind = .moneyIn
        draft.suggestCategory(from: [payment(kind: .moneyIn, category: .refund)])
        #expect(draft.incomeCategory == .refund)
        #expect(draft.suggestedCategory == .refund)
    }

    @Test func manualExpenseChoiceSurvivesNote() {
        let draft = AddPaymentModel(editing: nil, currencyCode: "GBP")
        draft.selectCategory(.shopping)
        draft.note = "Coffee"
        draft.suggestCategory(from: [payment(kind: .moneyOut, category: .eatingOut)])
        #expect(draft.category == .shopping)
        #expect(draft.suggestedCategory == nil)
    }

    @Test func manualIncomeChoiceSurvivesNote() {
        let draft = AddPaymentModel(editing: nil, currencyCode: "GBP")
        draft.kind = .moneyIn
        draft.selectCategory(.gift)
        draft.note = "Coffee"
        draft.suggestCategory(from: [payment(kind: .moneyIn, category: .refund)])
        #expect(draft.incomeCategory == .gift)
        #expect(draft.suggestedCategory == nil)
    }

    @Test func explicitReselectionAndKindReset() {
        let draft = AddPaymentModel(editing: nil, currencyCode: "GBP")
        let past = [payment(kind: .moneyOut, category: .eatingOut),
                    payment(kind: .moneyIn, category: .refund)]
        draft.selectCategory(.groceries)
        draft.note = "Coffee"
        draft.suggestCategory(from: past)
        #expect(draft.category == .groceries)
        draft.kind = .moneyIn
        draft.suggestCategory(from: past)
        #expect(draft.incomeCategory == .refund)
        draft.kind = .moneyOut
        draft.suggestCategory(from: past)
        #expect(draft.category == .eatingOut)
    }
}
