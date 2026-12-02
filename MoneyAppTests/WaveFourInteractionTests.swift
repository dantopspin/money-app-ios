import Foundation
import SwiftUI
import Testing
@testable import MoneyApp

@MainActor
struct WaveFourInteractionTests {
    @Test func tourFramesOnlyInvalidateWhilePlaying() {
        let model = TourModel()
        let stop = TourStop(order: 1, title: "Today", message: "Your number")
        let original = CGRect(x: 20, y: 40, width: 100, height: 80)
        model.register(stop, frame: original)
        #expect(model.frameRevision == 0)
        #expect(model.begin(visibleIn: CGRect(x: 0, y: 0, width: 400, height: 800)))
        let moved = original.offsetBy(dx: 20, dy: 30)
        model.register(stop, frame: moved)
        #expect(model.frameRevision == 1)
        #expect(model.frame(for: stop) == moved)
        model.register(stop, frame: moved)
        #expect(model.frameRevision == 1)
        model.end()
        model.register(stop, frame: original)
        #expect(model.frameRevision == 1)
    }

    @Test func threeDecimalCurrencyKeepsItsFraction() {
        let locale = Locale(identifier: "en_US")
        let money = Money(minorUnits: 1100, currencyCode: "KWD")
        let input = AmountInput(money: money)
        #expect(AmountDisplay.resultText(input, currencyCode: "KWD", locale: locale) == money.formatted(locale: locale))
        let whole = Money(minorUnits: 1000, currencyCode: "KWD")
        #expect(AmountDisplay.resultText(AmountInput(money: whole), currencyCode: "KWD", locale: locale) == whole.formatted(locale: locale, showsFraction: false))
    }

    @Test func cancelledAnimationDoesNotRunBody() async {
        let task = Task { @MainActor in
            var ran = false
            await Animation.appHero.run { ran = true }
            return ran
        }
        task.cancel()
        let ran = await task.value
        #expect(!ran)
    }
}
