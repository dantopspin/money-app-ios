import SwiftUI
import Testing
import UIKit
@testable import MoneyApp

@MainActor
struct NativeNavigationFeelTests {
    @Test("Switching to a different tab swaps immediately without emitting a retap event")
    func switchingTabSwapsImmediately() {
        let router = AppRouter()
        router.selectedTab = .today
        router.isAddMenuOpen = true

        router.handleTabTap(.history)
        #expect(router.selectedTab == .history)
        #expect(!router.isAddMenuOpen)
        #expect(router.tabRetapEvent == nil)

        router.handleTabTap(.plan)
        #expect(router.selectedTab == .plan)
        #expect(router.tabRetapEvent == nil)
    }

    @Test("Re-tapping the active tab emits distinct retap events for pop-to-root then scroll-to-top")
    func retappingActiveTabEmitsDistinctEvents() {
        let router = AppRouter()
        router.selectedTab = .today
        router.isAddMenuOpen = true

        router.handleTabTap(.today)
        let first = router.tabRetapEvent
        #expect(first?.tab == .today)
        #expect(!router.isAddMenuOpen)

        router.handleTabTap(.today)
        let second = router.tabRetapEvent
        #expect(second?.tab == .today)
        #expect(second != first)
    }

    @Test("Interactive pop gesture stays enabled when a pushed destination hides the navigation bar")
    func interactivePopRemainsEnabledWithHiddenBar() throws {
        let root = UIViewController()
        let nav = UINavigationController(rootViewController: root)
        nav.loadViewIfNeeded()

        let coordinator = InteractivePopCoordinator()
        coordinator.attach(to: nav)

        let recognizer = try #require(nav.interactivePopGestureRecognizer)
        #expect(recognizer.isEnabled)
        // At root with visible bar, UIKit's original delegate stays untouched.
        #expect(recognizer.delegate !== coordinator)
        #expect(coordinator.gestureRecognizerShouldBegin(recognizer) == false)

        // Push a second VC with a hidden navigation bar (e.g. ProPlansView).
        let pushed = UIViewController()
        pushed.navigationItem.hidesBackButton = true
        nav.setNavigationBarHidden(true, animated: false)
        nav.pushViewController(pushed, animated: false)
        coordinator.attach(to: nav)
        #expect(nav.viewControllers.count == 2)
        #expect(recognizer.delegate === coordinator)
        #expect(coordinator.gestureRecognizerShouldBegin(recognizer) == true)
    }
}
