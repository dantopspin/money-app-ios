import Foundation
import Testing
@testable import MoneyApp

@MainActor
struct WaveOneFinancialTests {
    @Test func dotThousands() {
        #expect(CSVImporter.parseAmount("1.500", fractionDigits: 2) == 150_000)
        #expect(CSVImporter.parseAmount("1.500", fractionDigits: 3) == 1_500)
        #expect(CSVImporter.parseAmount("1.50", fractionDigits: 2) == 150)
    }

    @Test func participantDoesNotRollOwnersPlan() throws {
        let original = CurrencyIntegrityTests().makeStore()
        let now = try #require(original.calendar.date(byAdding: .day, value: 1, to: original.plan.end))
        let sharing = SharedPlanService(state: .init(role: .participant, zoneName: "SharedPlan", zoneOwnerName: "owner", planName: "Test", joinedOn: original.plan.start))
        let store = MoneyStore(snapshot: original.snapshot, now: now, calendar: original.calendar, sharing: sharing)
        let end = store.plan.end
        #expect(!store.rollCyclesIfNeeded())
        #expect(store.plan.end == end)
        #expect(store.archivedCycles.isEmpty)
    }

    @Test func logIntentParsesInDefaultCardsCurrency() throws {
        let store = CurrencyIntegrityTests().makeStore()
        let yen = try #require(store.cards.first { $0.currencyCode == "JPY" })
        store.defaultCardID = yen.id
        let items = LogPaymentIntent.parse("Ramen 1500", in: store)
        #expect(items.first?.minorUnits == 1500)
        #expect(store.saveSpoken(items, cardID: yen.id))
        #expect(store.payments.first?.amount == Money(minorUnits: 1500, currencyCode: "JPY"))
    }

    @Test func catchChoosesMatchingSpendableCard() throws {
        let store = CurrencyIntegrityTests().makeStore()
        let yen = try #require(store.cards.first { $0.currencyCode == "JPY" })
        #expect(store.catchPayment(amount: Money(minorUnits: 1500, currencyCode: "JPY"), merchant: "Ramen"))
        #expect(store.checkItems.first?.suggestedCardID == yen.id)
    }

    @Test func freshRatesRepairForeignOpeningCash() async throws {
        let store = CurrencyIntegrityTests().makeStore()
        store.rates = nil
        store.plan.cycleOpeningCash = 100_000
        let now = store.now
        let refreshed = await store.refreshRates(force: true, fetch: {
            RateTable(base: "GBP", rates: ["GBP": 1, "JPY": 200], updatedAt: now)
        })
        #expect(refreshed)
        #expect(store.plan.cycleOpeningCash == 125_000)
        #expect(store.plan.limit.minorUnits == 125_000)
    }

    @Test func draftsRejectOverflow() {
        let card = CardEditorModel(card: nil, defaultCurrency: "GBP")
        card.name = "Cash"
        card.openingBalance = Decimal(Int.max)
        #expect(!card.canSave)
        var debt = DebtDraft(direction: .iOwe, currencyCode: "GBP")
        debt.person = "Sam"
        debt.amount = Decimal(Int.max)
        #expect(!debt.canSave)
        #expect(debt.makeDebt() == nil)
        var thing = OwnedThingDraft(currencyCode: "GBP")
        thing.name = "Car"
        thing.value = Decimal(Int.max)
        #expect(!thing.canSave)
        #expect(thing.makeThing() == nil)
    }
}
