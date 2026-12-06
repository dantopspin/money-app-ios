import CoreMotion
import Observation
import SwiftUI

/// How far the phone is tilted from the way it's being held, −1…1 on each axis.
/// Cards lean with it, their sheen slides and their shadow falls away (`CardTilt`,
/// `MovingSheen`, `TiltShadow`), so the stack reads as objects under one light.
///
/// Gravity, not attitude: no permission prompt, no compass, and it doesn't drift.
/// The rest position follows the hand slowly, so any natural grip is neutral and
/// only a deliberate tilt moves the cards. Values are smoothed and rounded, so a
/// still phone redraws nothing. Runs only while Today is on screen and the app is
/// active; never with Reduce Motion or Low Power Mode.
@MainActor
@Observable
final class DeviceTilt {
    /// Right edge down is positive.
    private(set) var x: Double = 0
    /// Top edge toward you is positive.
    private(set) var y: Double = 0

    @ObservationIgnored private let manager = CMMotionManager()
    @ObservationIgnored private var rest: SIMD2<Double>?
    @ObservationIgnored private var smoothed = SIMD2<Double>(0, 0)
    @ObservationIgnored private(set) var isRunning = false

    /// Starts or stops the updates; calling it again with the same value does nothing.
    func setRunning(_ running: Bool) {
        let allowed = running && manager.isDeviceMotionAvailable && !ProcessInfo.processInfo.isLowPowerModeEnabled
        guard allowed != isRunning else { return }
        isRunning = allowed
        if allowed {
            manager.deviceMotionUpdateInterval = 1.0 / 30
            manager.startDeviceMotionUpdates(to: .main) { [weak self] motion, _ in
                guard let gravity = motion?.gravity else { return }
                let sample = SIMD2(gravity.x, gravity.y)
                MainActor.assumeIsolated { self?.take(sample) }
            }
        } else {
            manager.stopDeviceMotionUpdates()
            rest = nil
            smoothed = .zero
            if x != 0 || y != 0 { x = 0; y = 0 }
        }
    }

    private func take(_ gravity: SIMD2<Double>) {
        let step = Self.step(gravity: gravity, rest: rest, smoothed: smoothed)
        rest = step.rest
        smoothed = step.smoothed
        if step.shown.x != x { x = step.shown.x }
        if step.shown.y != y { y = step.shown.y }
    }

    /// One update, pure so it can be tested: the rest position drifts toward the
    /// hand, the offset from it is scaled so ±0.35 g is a full tilt and clamped,
    /// then low-passed. `shown` is rounded to 1/50 so tiny tremors don't redraw.
    static func step(gravity: SIMD2<Double>, rest: SIMD2<Double>?, smoothed: SIMD2<Double>)
        -> (rest: SIMD2<Double>, smoothed: SIMD2<Double>, shown: SIMD2<Double>) {
        let start = rest ?? gravity
        let newRest = start + (gravity - start) * 0.015
        let offset = (gravity - newRest) / 0.35
        let target = SIMD2(min(1, max(-1, offset.x)), min(1, max(-1, offset.y)))
        let newSmoothed = smoothed + (target - smoothed) * 0.25
        let shown = SIMD2((newSmoothed.x * 50).rounded() / 50, (newSmoothed.y * 50).rounded() / 50)
        return (newRest, newSmoothed, shown)
    }
}

extension EnvironmentValues {
    /// Today's tilt source. Nil elsewhere, where cards stay still.
    @Entry var deviceTilt: DeviceTilt? = nil
}

/// Leans a card with the phone. Cards deeper in the pile lean less, so the pile has
/// depth. A render-only transform: layout, hit areas and VoiceOver frames don't move.
struct CardTilt: ViewModifier {
    /// 0 is the front card.
    var depth = 0
    @Environment(\.deviceTilt) private var tilt
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        let x = reduceMotion ? 0 : (tilt?.x ?? 0)
        let y = reduceMotion ? 0 : (tilt?.y ?? 0)
        let k = max(0.3, 1 - Double(depth) * 0.18)
        content
            .rotation3DEffect(.degrees(y * 5 * k), axis: (x: 1, y: 0, z: 0), perspective: 0.35)
            .rotation3DEffect(.degrees(x * 7 * k), axis: (x: 0, y: 1, z: 0), perspective: 0.35)
    }
}

/// The card tints' sheen (`Card.Tint.surfaceSheen`: two shoulders, the same stops and
/// colours) with its axis slid by the tilt, so the light seems to move across the card.
/// It sits in the surface, under the words, and only shifts tested colours along the
/// card, so contrast is unchanged. Increase Contrast keeps it off, as the original does.
struct MovingSheen: View {
    let shoulder: Color
    /// The surface's corners. Elliptical on a stack strip, whose shape is drawn tall
    /// and squeezed (`StackCardFace.foldedShape`), so they come out round.
    var cornerSize = CGSize(width: Metrics.cardRadius, height: Metrics.cardRadius)
    @Environment(\.deviceTilt) private var tilt
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let x = reduceMotion ? 0 : (tilt?.x ?? 0)
        let y = reduceMotion ? 0 : (tilt?.y ?? 0)
        RoundedRectangle(cornerSize: cornerSize, style: .continuous)
            .fill(LinearGradient(stops: [
                .init(color: .clear, location: 0),
                .init(color: shoulder, location: 0.24),
                .init(color: .clear, location: 0.43),
                .init(color: shoulder, location: 0.64),
                .init(color: .clear, location: 1)
            ], startPoint: UnitPoint(x: -x * 0.45, y: -y * 0.25),
               endPoint: UnitPoint(x: 1 - x * 0.45, y: 1 - y * 0.25)))
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}

/// A soft shadow that falls away from the light as the phone tilts, added to the
/// card's own elevation. On the surface shape only, so it costs one shape's shadow.
struct TiltShadow: ViewModifier {
    @Environment(\.deviceTilt) private var tilt
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        let x = reduceMotion ? 0 : (tilt?.x ?? 0)
        let y = reduceMotion ? 0 : (tilt?.y ?? 0)
        let isLive = tilt?.isRunning == true && !reduceMotion
        content
            .shadow(color: Palette.obsidian.opacity(isLive ? 0.10 : 0), radius: 12, x: -x * 8, y: 4 - y * 4)
    }
}
