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

    @Test func cardStackDepthIsBoundedAndAggregateStaysFullWidth() {
        for count in [1, 2, 6, 20, 100] {
            #expect(CardStackLayout.restScale(index: 0, count: count, isAggregate: true, flat: false) == 1)
            for index in 1..<count {
                let scale = CardStackLayout.restScale(index: index, count: count, isAggregate: false, flat: false)
                #expect(scale >= 0.964 && scale <= 0.988)
                #expect(CardStackLayout.restScale(index: index, count: count, isAggregate: false, flat: true) == 1)
            }
        }
    }

    @Test func cardStackRestGeometryReservesAggregateAndFinalStrip() {
        for (height, peek) in [(CGFloat(196), CGFloat(56)), (CGFloat(420), CGFloat(170))] {
            #expect(CardStackLayout.restHeight(count: 0, hasAggregate: false, height: height, peek: peek) == 0)
            #expect(CardStackLayout.restHeight(count: 1, hasAggregate: true, height: height, peek: peek) == height)
            let first = CardStackLayout.restTop(index: 1, hasAggregate: true, height: height, peek: peek, spread: 0)
            #expect(first >= height)
            let last = CardStackLayout.restTop(index: 5, hasAggregate: true, height: height, peek: peek, spread: 0)
            #expect(last - first == 4 * peek)
            #expect(CardStackLayout.restHeight(count: 6, hasAggregate: true, height: height, peek: peek) == last + CardStackLayout.compactHeight(height: height, peek: peek))
        }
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
