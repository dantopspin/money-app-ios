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

extension StateMachineTests {
    @Test func receiptRejectsSupersededResults() {
        let token = UUID()
        var state = ReceiptScanState.reading(token)
        state.finish(token: UUID(), result: .failed)
        #expect(state == .reading(token))
        state.finish(token: token, result: .failed)
        #expect(state == .failed)
        state.finish(token: token, result: .idle)
        #expect(state == .failed)
    }

    @Test func syncCoalescesRequests() {
        var state = SharedSyncPhase.idle
        let transition1 = state.begin()
        #expect(transition1)
        let transition2 = state.begin()
        #expect(!transition2)
        let transition3 = state.begin()
        #expect(!transition3)
        #expect(state == .queued)
        let transition4 = state.end(succeeded: true)
        #expect(transition4)
        #expect(state == .idle)
        let transition5 = state.begin()
        #expect(transition5)
        let transition6 = state.begin()
        #expect(!transition6)
        let transition7 = state.end(succeeded: false)
        #expect(!transition7)
        #expect(state == .idle)
    }
}
