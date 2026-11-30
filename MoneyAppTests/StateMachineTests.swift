import Foundation
import Testing
@testable import MoneyApp

/// The app's explicit state machines (see CLAUDE.md › State).
@MainActor
struct StateMachineTests {
    @Test func routerShowsOneSheetAtATime() {
        let router = AppRouter()
        router.presentSettings()
        router.presentAdd(from: "add.today")
        #expect(router.sheet == .add(source: "add.today"))
        #expect(router.addSourceID == "add.today")

        router.presentCheckList()
        #expect(router.sheet == .checkList)
        #expect(router.addSourceID == nil)
    }

    @Test func onlyAReturnFromTheBackgroundCountsAsAnOpen() {
        let router = AppRouter()
        #expect(router.opens == 1)
        router.sceneDidBecomeActive()
        #expect(router.opens == 1)
        router.sceneDidEnterBackground()
        router.sceneDidBecomeActive()
        #expect(router.opens == 2)
    }

    @Test func onboardingIgnoresADoubleTap() {
        let model = OnboardingModel(region: Locale.Region("KZ"), currencyCode: "KZT")
        model.next()
        model.next()
        #expect(model.step == .card)
    }

    @Test func cardNamesFollowTheRegion() {
        let kazakhstan = OnboardingModel(region: Locale.Region("KZ"), currencyCode: "KZT")
        #expect(kazakhstan.cardName == "Kaspi Gold")
        #expect(kazakhstan.banks.last?.tint == .bone)

        let elsewhere = OnboardingModel(region: Locale.Region("FR"), currencyCode: "EUR")
        #expect(elsewhere.banks.count == 3)
    }

    @Test func exampleSpendsAreRoundAmounts() {
        let model = OnboardingModel(region: Locale.Region("US"), currencyCode: "USD")
        for key: AmountInput.Key in [.digit(3), .digit(0), .digit(0), .digit(0)] {
            model.balance.press(key)
        }
        #expect(model.examples.map(\.amount) == [600, 900, 1_500])
    }

    @Test func changingCurrencyClearsAmounts() {
        let model = OnboardingModel(region: Locale.Region("US"), currencyCode: "USD")
        model.balance.press(.digit(5))
        model.save(model.draft(for: .rent))
        model.currencyCode = "EUR"
        #expect(model.balance.isEmpty)
        #expect(model.bills.isEmpty)
    }
}
