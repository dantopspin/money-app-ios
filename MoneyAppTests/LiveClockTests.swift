import Foundation
import Testing
@testable import MoneyApp

@MainActor
struct LiveClockTests {
    @Test func wallTimeDoesNotInvalidateSameDayUntilMutation() throws {
        let store = MoneyStore.sample()
        let start = store.now
        let later = start.addingTimeInterval(60)
        store.liveClock = { later }
        // Match the live calendar so this probe isolates clock movement.
        store.calendar = .current
        let revision = store.revision
        if store.calendar.isDate(start, inSameDayAs: later), later < store.plan.end {
            #expect(store.refreshLiveClock() == later)
            #expect(store.revision == revision)
        }
        #expect(store.refreshTransactionClock() == later)
        #expect(store.now == later)
    }

    @Test func newDraftTracksTodayButExplicitAndEditedDatesSurvive() throws {
        let store = MoneyStore.sample()
        let card = try #require(store.cards.first)
        let draft = AddPaymentModel(editing: nil, currencyCode: card.currencyCode)
        draft.start(in: store)
        let later = store.now.addingTimeInterval(3600)
        draft.updateToday(later)
        #expect(draft.date == later)
        let historical = later.addingTimeInterval(-86400)
        draft.selectDate(historical)
        draft.updateToday(later)
        #expect(draft.date == historical)
        let payment = Payment(amount: Money(minorUnits: 100, currencyCode: card.currencyCode), category: .groceries, cardID: card.id, date: historical)
        let edited = AddPaymentModel(editing: payment, currencyCode: card.currencyCode)
        edited.start(in: store)
        edited.updateToday(later)
        #expect(edited.date == historical)
    }

    @Test func midnightRefreshAndQuickLogUseLiveInstant() throws {
        let store = MoneyStore.sample()
        store.calendar = .current
        let nextDay = try #require(store.calendar.date(byAdding: .day, value: 1, to: store.calendar.startOfDay(for: store.now)))
        let instant = nextDay.addingTimeInterval(600)
        store.liveClock = { instant }
        let spendable = store.cards.first { $0.isSpendable }
        let card = try #require(spendable)
        let template = Payment(amount: Money(minorUnits: 100, currencyCode: card.currencyCode), category: .groceries, cardID: card.id)
        #expect(store.quickLog(template, to: card.id))
        #expect(store.startOfToday == nextDay)
        #expect(store.payments.last?.date == instant)
    }

    @Test func newDraftMatchesBillAfterSameDayClockAdvance() throws {
        let calendar = Calendar.current
        let day = calendar.startOfDay(for: .now)
        let start = try #require(calendar.date(bySettingHour: 9, minute: 0, second: 0, of: day))
        let later = start.addingTimeInterval(4 * 3600)
        let store = MoneyStore.sample(now: start, calendar: calendar)
        store.liveClock = { later }
        let draft = AddPaymentModel(editing: nil, currencyCode: store.currencyCode)
        draft.start(in: store)
        #expect(draft.date == later)
        #expect(store.now == later)
    }

    @Test func paydayRollsBeforeNewQuickLog() throws {
        let store = MoneyStore.sample()
        let end = store.plan.end
        let instant = end.addingTimeInterval(600)
        store.liveClock = { instant }
        let spendable = store.cards.first { $0.isSpendable }
        let card = try #require(spendable)
        let template = Payment(amount: Money(minorUnits: 100, currencyCode: card.currencyCode), category: .groceries, cardID: card.id)
        #expect(store.quickLog(template, to: card.id))
        #expect(store.plan.contains(instant))
        #expect(store.payments.last?.date == instant)
        #expect(!store.archivedCycles.isEmpty)
    }

    @Test func fixtureClockRemainsDeterministic() {
        let store = MoneyStore.sample()
        let pinned = store.now
        #expect(store.refreshTransactionClock() == pinned)
        #expect(store.now == pinned)
    }
}
