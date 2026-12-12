import Foundation
import SwiftUI
import Testing
import UIKit
@testable import MoneyApp

@MainActor
struct NavigationAndFeedbackTests {
    @Test func tabBarUsesApprovedIconsAndSymbolsResolveOnRuntime() {
        let iconsByTab = Dictionary(uniqueKeysWithValues: AppTabBar.tabs.map { ($0.tab, $0.icon) })
        #expect(iconsByTab[.today] == "house.fill")
        #expect(iconsByTab[.history] == "clock.arrow.circlepath")
        #expect(iconsByTab[.plan] == "calendar")

        #expect(AppIcons.drawnName(for: "house.fill") == nil)
        #expect(AppIcons.drawnName(for: "clock.arrow.circlepath") == nil)
        #expect(AppIcons.drawnName(for: "calendar") == "money.calendar")
        #expect(UIImage(systemName: "house.fill") != nil)
        #expect(UIImage(systemName: "clock.arrow.circlepath") != nil)
        #expect(UIImage(systemName: "plus") != nil)
    }

    @Test func pressableActionStyleConfigurationsMatchSpec() {
        let action = PressableButtonStyle.pressableAction
        #expect(action.pressedScale == 0.96)
        #expect(action.tactileCard == false)
        #expect(action.emitsHaptic == true)
        #expect(action.dimsWhenDisabled == true)

        let undimmed = PressableButtonStyle.pressableActionUndimmed
        #expect(undimmed.pressedScale == 0.96)
        #expect(undimmed.tactileCard == false)
        #expect(undimmed.emitsHaptic == true)
        #expect(undimmed.dimsWhenDisabled == false)

        // Protected card/carousel styles remain distinct and intact
        let card = PressableButtonStyle.cardPressable
        #expect(card.tactileCard == true)
        #expect(card.emitsHaptic == true)

        let carousel = PressableButtonStyle.carouselCardPressable
        #expect(carousel.tactileCard == true)
        #expect(carousel.emitsHaptic == false)
    }

    @Test func resetForOnboardingClearsAllNavigationAndModalState() {
        let router = AppRouter()
        router.selectedTab = .history
        router.todayDestination = .settings
        router.historyDestination = .charts
        router.sheet = .snap
        router.requestManualEntryFromReceipt()
        router.receive(.plan, isReady: true, locked: true)
        router.isAddMenuOpen = true
        router.isTouring = true
        router.reviewSavedPaymentID = UUID()

        router.resetForOnboarding()

        #expect(router.selectedTab == .today)
        #expect(router.todayDestination == nil)
        #expect(router.historyDestination == nil)
        #expect(router.sheet == nil)
        #expect(router.deferredRoute == nil)
        #expect(router.pendingManualEntry == false)
        #expect(router.isAddMenuOpen == false)
        #expect(router.isTouring == false)
        #expect(router.reviewSavedPaymentID == nil)
    }

    @Test func clearForWriteBlockCancelsDeferredRoutesAndDestinations() {
        let router = AppRouter()
        router.selectedTab = .history
        router.historyDestination = .charts
        router.todayDestination = .settings
        router.sheet = .voice
        router.receive(.add, isReady: true, locked: true)
        #expect(router.deferredRoute == .add)

        router.clearForWriteBlock()

        #expect(router.deferredRoute == nil)
        #expect(router.sheet == nil)
        #expect(router.todayDestination == nil)
        #expect(router.historyDestination == nil)
        #expect(router.pendingManualEntry == false)
        #expect(router.isAddMenuOpen == false)
        #expect(router.isTouring == false)
    }

    @Test func directSheetPresentationCancelsStaleManualEntryHandoff() {
        let router = AppRouter()
        router.sheet = .snap
        router.requestManualEntryFromReceipt()
        #expect(router.pendingManualEntry == true)

        router.isAddMenuOpen = true
        router.presentVoice()

        #expect(router.sheet == .voice)
        #expect(router.pendingManualEntry == false)
        #expect(router.isAddMenuOpen == false)
        #expect(!router.completeManualEntryHandoff(isReady: true, locked: false))
    }

    @Test func tabSelectionAndRetapEmitOrderedNoncesAndCloseAddMenu() {
        let router = AppRouter()
        router.isAddMenuOpen = true
        router.handleTabTap(.history)
        #expect(router.selectedTab == .history)
        #expect(router.isAddMenuOpen == false)
        #expect(router.tabRetapEvent == nil)

        router.handleTabTap(.history)
        #expect(router.tabRetapEvent?.tab == .history)
        let firstNonce = router.tabRetapEvent?.nonce ?? 0
        #expect(firstNonce == 1)

        router.handleTabTap(.history)
        #expect(router.tabRetapEvent?.nonce == firstNonce + 1)
    }

    @Test func lockedExternalRouteDefersAndReplaysOnceOnUnlock() {
        let router = AppRouter()
        router.sheet = .voice
        router.open(URL(string: "moneyapp://plan")!, isReady: true, locked: true)
        #expect(router.deferredRoute == .plan)

        router.clearForLock()
        #expect(router.sheet == nil)
        #expect(router.deferredRoute == .plan)

        // Still locked -> does not replay
        router.replayDeferred(isReady: true, locked: true)
        #expect(router.deferredRoute == .plan)
        #expect(router.selectedTab == .today)

        // Unlocked -> replays once and clears deferredRoute
        router.replayDeferred(isReady: true, locked: false)
        #expect(router.deferredRoute == nil)
        #expect(router.selectedTab == .plan)

        // Unknown host / not-ready URL ignored
        router.open(URL(string: "moneyapp://unknown")!, isReady: true, locked: false)
        #expect(router.selectedTab == .plan)
        router.open(URL(string: "moneyapp://add")!, isReady: false, locked: false)
        #expect(router.sheet == nil)
    }

    @Test func hapticModifierConditionGatesResetTransitions() {
        let optionalAppear = HapticModifier<Int?>(
            feedback: .success,
            trigger: nil,
            condition: { _, new in (new ?? 0) > 0 }
        )
        #expect(optionalAppear.condition(nil, 3) == true)
        #expect(optionalAppear.condition(3, nil) == false)
        #expect(optionalAppear.condition(nil, 0) == false)

        let boolBecomeTrue = HapticModifier<Bool>(
            feedback: .success,
            trigger: false,
            condition: { _, new in new }
        )
        #expect(boolBecomeTrue.condition(false, true) == true)
        #expect(boolBecomeTrue.condition(true, false) == false)
    }

    @Test func rapidExternalRoutesWhileLockedKeepOnlyLatestAndNeverDoubleReplay() {
        let router = AppRouter()
        router.receive(.add, isReady: true, locked: true)
        router.receive(.voice, isReady: true, locked: true)
        router.receive(.settings, isReady: true, locked: true)
        #expect(router.deferredRoute == .settings)

        router.replayDeferred(isReady: true, locked: false)
        #expect(router.deferredRoute == nil)
        #expect(router.selectedTab == .today)
        #expect(router.todayDestination == .settings)

        // Second replay is a no-op
        router.todayDestination = nil
        router.replayDeferred(isReady: true, locked: false)
        #expect(router.todayDestination == nil)
    }
}
