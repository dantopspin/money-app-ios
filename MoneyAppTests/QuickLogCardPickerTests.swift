import Foundation
import Testing
@testable import MoneyApp

@MainActor
struct QuickLogCardPickerTests {
    @Test("Dropdown offers all spendable cards when 2+ exist, and falls back to all cards when only 1 spendable card exists")
    func selectableCardsCoverSingleSpendablePlusTracked() {
        let bofa = Card(name: "Bank of America", currencyCode: "USD", tint: .ocean, openingBalance: 100_000, isSpendable: true)
        let amex = Card(name: "Amex", currencyCode: "USD", tint: .ink, openingBalance: 0, isSpendable: false)
        let chase = Card(name: "Chase", currencyCode: "USD", tint: .violet, openingBalance: 50_000, isSpendable: true)
        let plan = SpendingPlan(
            limit: Money(minorUnits: 100_000, currencyCode: "USD"),
            start: .now,
            end: Calendar.current.date(byAdding: .day, value: 14, to: .now)!
        )

        let oneSpendable = MoneyStore(snapshot: MoneySnapshot(cards: [bofa, amex], payments: [], bills: [], plan: plan, checkItems: []))
        #expect(QuickLogSection.selectableCards(in: oneSpendable).map(\.id) == [bofa.id, amex.id])

        let twoSpendable = MoneyStore(snapshot: MoneySnapshot(cards: [bofa, chase, amex], payments: [], bills: [], plan: plan, checkItems: []))
        #expect(QuickLogSection.selectableCards(in: twoSpendable).map(\.id) == [bofa.id, chase.id])
    }

    @Test("Resilient target falls back cleanly when stored card ID is deleted or missing")
    func resolvedTargetFallsBackWhenStoredIDIsOrphaned() {
        let bofa = Card(name: "Bank of America", currencyCode: "USD", tint: .ocean, openingBalance: 100_000, isSpendable: true)
        let amex = Card(name: "Amex", currencyCode: "USD", tint: .ink, openingBalance: 0, isSpendable: false)
        let plan = SpendingPlan(
            limit: Money(minorUnits: 100_000, currencyCode: "USD"),
            start: .now,
            end: Calendar.current.date(byAdding: .day, value: 14, to: .now)!
        )

        let store = MoneyStore(snapshot: MoneySnapshot(cards: [bofa, amex], payments: [], bills: [], plan: plan, checkItems: []))
        // Orphaned UUID falls back to default / spendable card.
        #expect(QuickLogSection.resolvedTarget(storedID: UUID().uuidString, in: store)?.id == bofa.id)
        // Selecting tracked card when only 1 spendable card exists is honored.
        #expect(QuickLogSection.resolvedTarget(storedID: amex.id.uuidString, in: store)?.id == amex.id)

        // When all cards are tracked, still falls back to first available card (never orphaned).
        let trackedOnly = MoneyStore(snapshot: MoneySnapshot(cards: [amex], payments: [], bills: [], plan: plan, checkItems: []))
        #expect(QuickLogSection.resolvedTarget(storedID: UUID().uuidString, in: trackedOnly)?.id == amex.id)
    }
}
