import Foundation
import Testing
@testable import MoneyApp

struct StateMachineTests {
    @Test func menuAndEntrance() {
        var state = AddBarPresentation.enteringClosed
        state.setOpen(true)
        #expect(state == .enteringOpen)
        state.settle()
        #expect(state == .settledOpen)
        state.setOpen(false)
        #expect(state == .settledClosed)
        state.settle()
        #expect(state == .settledClosed)
    }

    @Test func accessorySuppression() {
        #expect(BottomAccessory.resolve(menuOpen: true, undo: nil, notice: .ratesFailed) == .none)
        #expect(BottomAccessory.resolve(menuOpen: false, undo: nil, notice: .ratesFailed) == .notice(.ratesFailed))
        #expect(BottomAccessory.resolve(menuOpen: false, undo: nil, notice: nil) == .none)
    }

    @Test func paydayRetry() {
        var state = PaydayPromptState.idle
        state.record(success: false)
        #expect(state == .failed)
        state.record(success: true)
        #expect(state == .idle)
    }

    @Test func staleReviewCompletion() {
        let token = UUID()
        let id = UUID()
        var state = TodayReviewState.scheduled(paymentID: id, token: token)
        state.finish(token: UUID())
        #expect(state == .scheduled(paymentID: id, token: token))
        state = .blocked
        state.finish(token: token)
        #expect(state == .blocked)
        state = .scheduled(paymentID: id, token: token)
        state.finish(token: token)
        #expect(state == .idle)
    }

    @Test func tourEligibility() {
        #expect(TourEligibility.resolve(seen: false, presenting: false, screenClear: true, hasStops: true) == .eligible)
        #expect(TourEligibility.resolve(seen: true, presenting: false, screenClear: true, hasStops: true) == .blocked)
        #expect(TourEligibility.resolve(seen: false, presenting: false, screenClear: false, hasStops: true) == .blocked)
        #expect(TourEligibility.resolve(seen: false, presenting: false, screenClear: true, hasStops: false) == .blocked)
        #expect(TourEligibility.resolve(seen: false, presenting: true, screenClear: false, hasStops: true) == .presenting)
    }
}
