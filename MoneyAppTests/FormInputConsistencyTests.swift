import Foundation
import Testing
import UIKit
@testable import MoneyApp

@MainActor
struct FormInputConsistencyTests {
    private struct DiskFull: Error {}

    private func makeStore(cards: [Card]? = nil, failingWrites: Bool = false) -> MoneyStore {
        let now = Date(timeIntervalSince1970: 1_760_000_000)
        let calendar = Calendar(identifier: .gregorian)
        let main = Card(name: "Main", currencyCode: "USD", tint: .violet, openingBalance: 200_000, isSpendable: true)
        let savings = Card(name: "Savings", currencyCode: "USD", tint: .mint, openingBalance: 50_000, isSpendable: false)
        let archived = Card(name: "Old Card", currencyCode: "USD", tint: .berry, openingBalance: 30_000, isSpendable: true, isArchived: true)
        let allCards = cards ?? [main, savings, archived]
        let plan = SpendingPlan(
            limit: Money(minorUnits: 150_000, currencyCode: "USD"),
            start: now,
            end: calendar.date(byAdding: .day, value: 14, to: now)!,
            cycleOpeningCash: 200_000
        )
        let snapshot = MoneySnapshot(cards: allCards, payments: [], bills: [], plan: plan, checkItems: [])
        let writer: SnapshotWriter? = failingWrites
            ? SnapshotWriter(save: { _ in throw DiskFull() }, remove: {})
            : nil
        return MoneyStore(snapshot: snapshot, now: now, calendar: calendar, writer: writer)
    }

    @Test func currencyKeyboardMatchesFractionDigitsAndSignedMode() {
        // Zero-decimal currencies -> numberPad
        for code in ["JPY", "KRW", "VND"] {
            #expect(CurrencyInfo.fractionDigits(for: code) == 0)
            #expect(CurrencyKeyboard.type(for: code) == .numberPad)
            #expect(CurrencyKeyboard.type(for: code, allowsNegative: true) == .numbersAndPunctuation)
        }

        // Two-decimal currencies -> decimalPad
        for code in ["USD", "EUR", "GBP", "RUB", "KZT"] {
            #expect(CurrencyInfo.fractionDigits(for: code) == 2)
            #expect(CurrencyKeyboard.type(for: code) == .decimalPad)
            #expect(CurrencyKeyboard.type(for: code, allowsNegative: true) == .numbersAndPunctuation)
        }

        // Three-decimal currencies -> decimalPad
        for code in ["KWD", "BHD", "OMR"] {
            #expect(CurrencyInfo.fractionDigits(for: code) == 3)
            #expect(CurrencyKeyboard.type(for: code) == .decimalPad)
            #expect(CurrencyKeyboard.type(for: code, allowsNegative: true) == .numbersAndPunctuation)
        }
    }

    @Test func moneyCheckedHandlesZeroTwoThreeDecimalsSignedAndOverflow() {
        // Zero-decimal (JPY)
        #expect(Money.checked(major: Decimal(1500), currencyCode: "JPY")?.minorUnits == 1500)
        // Two-decimal (USD)
        #expect(Money.checked(major: Decimal(string: "12.34")!, currencyCode: "USD")?.minorUnits == 1234)
        // Three-decimal (KWD)
        #expect(Money.checked(major: Decimal(string: "1.234")!, currencyCode: "KWD")?.minorUnits == 1234)
        // Signed negative balance (credit card / reconciliation)
        #expect(Money.checked(major: Decimal(string: "-450.75")!, currencyCode: "USD")?.minorUnits == -45_075)
        // Invalid NaN & overflow rejected
        #expect(Money.checked(major: Decimal.nan, currencyCode: "USD") == nil)
        let huge = Decimal(Int.max) * Decimal(100)
        #expect(Money.checked(major: huge, currencyCode: "USD") == nil)
        #expect(Money.checked(major: -huge, currencyCode: "KWD") == nil)
    }

    @Test func draftModelsEnforceSaveEligibilityConsistently() {
        // OwnedThingDraft
        var thing = OwnedThingDraft(currencyCode: "KWD")
        #expect(!thing.canSave)
        thing.name = "   "
        thing.value = Decimal(string: "5.250")
        #expect(!thing.canSave)
        thing.name = "Watch"
        #expect(thing.canSave)
        #expect(thing.makeThing()?.value.minorUnits == 5250)
        thing.value = Decimal(-10)
        #expect(!thing.canSave)
        thing.value = Decimal(Int.max) * Decimal(10)
        #expect(!thing.canSave)

        // DebtDraft
        var debt = DebtDraft(direction: .owedToMe, currencyCode: "JPY")
        #expect(!debt.canSave)
        debt.person = "Alex"
        debt.amount = Decimal(0)
        #expect(!debt.canSave)
        debt.amount = Decimal(5000)
        #expect(debt.canSave)
        #expect(debt.makeDebt()?.amount.minorUnits == 5000)

        // CardEditorModel accepts negative opening balance for credit cards, rejects overflow
        let card = CardEditorModel(card: nil, defaultCurrency: "USD")
        card.name = "Credit"
        card.openingBalance = Decimal(string: "-1200.50")
        #expect(card.canSave)
        #expect(card.openingMinorUnits == -120_050)
        card.openingBalance = Decimal(Int.max) * Decimal(10)
        #expect(!card.canSave)
    }

    @Test func planReserveValidationRejectsNegativeOverflowAndOverCap() {
        let store = makeStore()
        let basis = store.planDraftBasis(payday: store.plan.end, spendable: [:])

        if case .invalid = basis.validateReserve(nil) {} else {
            Issue.record("Expected nil reserve to be invalid")
        }

        if case .valid(let zero) = basis.validateReserve(Decimal(0)) {
            #expect(zero.minorUnits == 0)
        } else {
            Issue.record("Expected 0 reserve to validate as 0")
        }

        if case .invalid = basis.validateReserve(Decimal(-1)) {} else {
            Issue.record("Expected negative reserve to be invalid")
        }

        if case .invalid = basis.validateReserve(Decimal(Int.max) * Decimal(10)) {} else {
            Issue.record("Expected overflowing reserve to be invalid")
        }

        let overCap = Decimal(basis.reserveCap) / Decimal(100) + Decimal(500)
        if case .exceedsCap = basis.validateReserve(overCap) {} else {
            Issue.record("Expected over-cap reserve to fail with exceedsCap")
        }
    }

    @Test func archivedAccountsAreRejectedForGoalTransfersAndRecurringIncome() {
        let store = makeStore()
        let savings = store.cards[1]
        let archived = store.cards[2]
        let goal = SavingsGoal(cardID: savings.id, name: "Trip", target: Money(minorUnits: 100_000, currencyCode: "USD"))
        #expect(store.saveGoal(goal))

        // Archived spendable card must be rejected for goal transfers
        let moved = store.moveGoalMoney(
            goalID: goal.id,
            otherCardID: archived.id,
            amount: Money(minorUnits: 5_000, currencyCode: "USD"),
            withdrawing: false
        )
        #expect(!moved)

        // Archived card must be rejected for recurring income
        let income = RecurringIncome(
            name: "Salary",
            amount: Money(minorUnits: 100_000, currencyCode: "USD"),
            cardID: archived.id,
            repeats: .monthly,
            nextExpectedDate: store.now
        )
        #expect(!store.saveRecurringIncome(income))
    }

    @Test func failedPersistencePreservesStoreStateForRetry() {
        let failing = makeStore(failingWrites: true)
        let fav = FavoritePayment(note: "Coffee", amount: Money(minorUnits: 450, currencyCode: "USD"), category: .eatingOut)
        #expect(!failing.saveFavorite(fav))
        #expect(failing.favoritePayments.isEmpty)

        let result = failing.commitPlanDraftDetailed(payday: failing.plan.end, rhythm: .monthly, spendable: [:], setAside: 1_000)
        #expect(result == .writeFailed)
        #expect(failing.plan.setAside == nil)
    }

    @Test func sheetManualEntryHandoffRespectsLockAndWriteBlock() {
        let router = AppRouter()
        router.sheet = .snap
        router.requestManualEntryFromReceipt()

        // Locked state cancels/blocks handoff
        #expect(!router.completeManualEntryHandoff(isReady: true, locked: true))
        #expect(router.sheet == nil)

        // Write-blocked (not ready) state blocks handoff
        router.sheet = .snap
        router.requestManualEntryFromReceipt()
        #expect(!router.completeManualEntryHandoff(isReady: false, locked: false))
        #expect(router.sheet == nil)

        // Ready and unlocked completes handoff to .add
        router.sheet = .snap
        router.requestManualEntryFromReceipt()
        #expect(router.completeManualEntryHandoff(isReady: true, locked: false))
        if case .add = router.sheet {} else {
            Issue.record("Expected router.sheet to be .add after manual entry handoff")
        }
    }

    @Test func financialValidationAndKeyboardsAreLanguageIndependent() {
        let defaults = UserDefaults.standard
        let previous = defaults.string(forKey: AppLanguage.storageKey)
        defer {
            if let previous { defaults.set(previous, forKey: AppLanguage.storageKey) }
            else { defaults.removeObject(forKey: AppLanguage.storageKey) }
        }

        for lang in [AppLanguage.english, .russian, .kazakh, .english] {
            defaults.set(lang.rawValue, forKey: AppLanguage.storageKey)
            #expect(CurrencyKeyboard.type(for: "JPY") == .numberPad)
            #expect(CurrencyKeyboard.type(for: "USD") == .decimalPad)
            #expect(CurrencyKeyboard.type(for: "KWD") == .decimalPad)
            #expect(Money.checked(major: Decimal(string: "19.99")!, currencyCode: "USD")?.minorUnits == 1999)
            #expect(Money.checked(major: Decimal(string: "2.345")!, currencyCode: "KWD")?.minorUnits == 2345)
        }
    }
}
