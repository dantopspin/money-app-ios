import Foundation
import SwiftUI
import Testing
@testable import MoneyApp

/// The livelier stack: the tilt's maths, and the hit a payment makes.
@MainActor
struct StackAliveTests {
    typealias Step = (rest: SIMD2<Double>, smoothed: SIMD2<Double>, shown: SIMD2<Double>)

    func run(_ samples: [SIMD2<Double>]) -> Step {
        var state: Step = (.zero, .zero, .zero)
        var rest: SIMD2<Double>?
        for sample in samples {
            state = DeviceTilt.step(gravity: sample, rest: rest, smoothed: state.smoothed)
            rest = state.rest
        }
        return state
    }

    @Test("However the phone is held, it starts level")
    func firstSampleIsNeutral() {
        let held = SIMD2(0.12, -0.74)
        #expect(run([held]).shown == .zero)
    }

    @Test("A deliberate tilt moves the cards, within −1…1, and the right way")
    func tiltDirectionAndBounds() {
        let held = SIMD2(0.0, -0.7)
        let right = run([held] + Array(repeating: SIMD2(0.2, -0.7), count: 12)).shown
        #expect(right.x > 0.3 && right.x <= 1)
        #expect(abs(right.y) < 0.05)
        let hard = run([held] + Array(repeating: SIMD2(-2.0, 2.0), count: 40)).shown
        #expect(hard.x >= -1 && hard.x < -0.5)
        #expect(hard.y <= 1 && hard.y > 0.5)
    }

    @Test("Held still in a new position, the cards settle back to level")
    func recentres() {
        let held = SIMD2(0.0, -0.7)
        let shown = run([held] + Array(repeating: SIMD2(0.25, -0.5), count: 600)).shown
        #expect(abs(shown.x) < 0.05 && abs(shown.y) < 0.05)
    }

    @Test("Shown values are rounded, so a tremor doesn't redraw")
    func rounded() {
        let held = SIMD2(0.0, -0.7)
        let shown = run([held, SIMD2(0.0001, -0.7001)]).shown
        #expect(shown == .zero)
        let moved = run([held] + Array(repeating: SIMD2(0.1, -0.7), count: 5)).shown
        #expect(moved.x > 0)
        #expect(abs(moved.x * 50 - (moved.x * 50).rounded()) < 1e-9)
    }

    @Test("The hit's spring settles and never produces a bad value", arguments: [true, false])
    func hitIsFinite(reduceMotion: Bool) {
        let timeline = KeyframeTimeline(initialValue: 0.0) {
            KeyframeTrack {
                SpringKeyframe(reduceMotion ? 0 : 1, duration: 0.08, spring: Spring(duration: 0.08, bounce: 0))
                SpringKeyframe(0, duration: 0.4, spring: Spring(duration: 0.4, bounce: 0.3))
            }
        }
        for step in 0...100 {
            #expect(timeline.value(time: timeline.duration * Double(step) / 100).isFinite)
        }
        #expect(abs(timeline.value(time: timeline.duration)) < 0.05)
    }
}

/// A strip in the stack is the card drawn tall and squeezed. Its corners must come
/// out as every other card's: 22 pt, continuous.
@MainActor
struct StackCardShapeTests {
    @Test("Squeezed to a strip, a card keeps the standard corners", arguments: [1.0, 0.6, 0.35, 0.25])
    func foldedCornersMatchCards(scale: Double) {
        let shape = StackCardFace.foldedShape(scale: scale)
        #expect(shape.style == .continuous)
        #expect(abs(shape.cornerSize.width - Metrics.cardRadius) < 0.001)
        #expect(abs(shape.cornerSize.height * scale - Metrics.cardRadius) < 0.001)
    }

    @Test("Words on every strip line up with Today's card, however narrow the strip is drawn", arguments: [1.0, 0.988, 0.976, 0.964])
    func wordsShareTodaysEdges(widthScale: Double) {
        let width = 366.0
        let inset = StackCardFace.sideInset(cardWidth: width, widthScale: widthScale)
        // Where the stack draws the strip's inset, after scaling about its centre.
        let leading = width / 2 + (inset - width / 2) * widthScale
        let trailing = width / 2 + (width - inset - width / 2) * widthScale
        #expect(abs(leading - Metrics.cardContentInset) < 0.001)
        #expect(abs(trailing - (width - Metrics.cardContentInset)) < 0.001)
    }
}

