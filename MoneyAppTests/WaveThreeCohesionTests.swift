import Foundation
import Testing
@testable import MoneyApp

@MainActor
struct WaveThreeCohesionTests {
    @Test func movingPaydayEarlierClampsDrafts() throws {
        let model = OnboardingModel(now: Date(timeIntervalSince1970: 1_800_000_000), currencyCode: "GBP")
        var early = model.draft(for: .rent)
        early.amount = 100
        model.save(early)
        var late = model.draft(for: .internet)
        late.amount = 200
        model.save(late)
        model.rhythm = .weekly
        #expect(model.bills.first(where: { $0.id == early.id })?.dueDate == early.dueDate)
        #expect(model.bills.first(where: { $0.id == late.id })?.dueDate == model.lastDayBeforePayday)
        #expect(model.bills.allSatisfy { $0.dueDate <= model.lastDayBeforePayday })
        model.save(late)
        #expect(model.bills.first(where: { $0.id == late.id })?.dueDate == model.lastDayBeforePayday)
        model.nextPayday = model.tomorrow
        #expect(model.bills.allSatisfy { $0.dueDate == model.today })
    }

    @Test func transcriptPreservesManualCategoriesAndIdentity() throws {
        var old = SpokenPaymentParser.parse("coffee 4.50, taxi 12", fractionDigits: 2)
        #expect(old.count == 2)
        old[0].category = .shopping
        let updated = SpokenPaymentParser.parse("coffee 4.50, taxi 12, lunch 8", fractionDigits: 2)
        let merged = SpokenPayment.preservingCategories(from: old, in: updated)
        #expect(merged.count == 3)
        #expect(merged.first?.id == old.first?.id)
        #expect(merged.first?.category == .shopping)
        #expect(merged.last?.id == updated.last?.id)
        let revised = SpokenPaymentParser.parse("coffee 5.50, taxi 12", fractionDigits: 2)
        let changed = SpokenPayment.preservingCategories(from: merged, in: revised)
        #expect(changed.first?.id == revised.first?.id)
        #expect(changed.first?.category == revised.first?.category)
    }

    @Test func identicalSpokenRowsRetainSeparateEdits() {
        var old = SpokenPaymentParser.parse("coffee 4, coffee 4", fractionDigits: 2)
        #expect(old.count == 2)
        guard old.count == 2 else { return }
        old[0].category = .shopping
        old[1].category = .fun
        let parsed = SpokenPaymentParser.parse("coffee 4, coffee 4, coffee 4", fractionDigits: 2)
        let merged = SpokenPayment.preservingCategories(from: old, in: parsed)
        #expect(merged.map(\.category) == [.shopping, .fun, .eatingOut])
        #expect(Set(merged.map(\.id)).count == 3)
    }

    @Test func voicePaymentCompletesFirstPaymentStep() throws {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let model = OnboardingModel(now: now, currencyCode: "GBP")
        model.balance = AmountInput(money: Money(minorUnits: 100_000, currencyCode: "GBP"))
        let store = MoneyStore.sample(now: now)
        model.commit(to: store)
        #expect(!model.hasFirstPayment)
        let existing = Set(store.payments.map(\.id))
        let items = SpokenPaymentParser.parse("coffee 4.50, salary 20", fractionDigits: 2)
        #expect(store.saveSpoken(items, cardID: model.cardID))
        model.recordSpokenPayments(in: store, excluding: existing)
        #expect(model.hasFirstPayment)
        #expect(model.spokenFirstPayments.count == 2)
        #expect(model.spokenFirstPayments.contains { $0.kind == .moneyIn })
        let example = try #require(model.examples.first)
        model.logExample(example, in: store)
        #expect(store.payments.count == 3)
        model.commit(to: store)
        #expect(!model.hasFirstPayment)
    }
}
