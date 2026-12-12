import CoreMotion
import Observation
import SwiftUI
import UIKit

/// How far the phone is tilted from the way it's being held, −1…1 on each axis,
/// plus where a finger is pressing on the pile (`press`). Cards lean with the sum
/// (`leanX`, `leanY`), their sheen slides and their shadow falls away (`CardTilt`,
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
    /// A finger on the pile, −1…1 from its centre; zero when nothing touches it.
    private(set) var press = SIMD2<Double>(0, 0)

    /// What the cards follow: the phone's tilt and a finger's press together.
    var leanX: Double { min(1, max(-1, x + press.x)) }
    var leanY: Double { min(1, max(-1, y + press.y)) }
    /// Something is leaning the cards: the sensor is on or a finger is down.
    var isLive: Bool { isRunning || press != .zero }

    /// How strongly a press leans the pile; less than a full tilt, like a fingertip.
    static let pressStrength = 0.8

    /// A finger at `location` in a pile of `size`. Animates the initial touch-down
    /// with `appTouchDown`, then tracks finger movement directly with a small dead-band
    /// so 120 Hz drags never spawn 120 overlapping spring transactions per second.
    func press(at location: CGPoint, in size: CGSize) {
        guard size.width > 0, size.height > 0 else { return }
        let point = SIMD2(Double(location.x / size.width) * 2 - 1, Double(location.y / size.height) * 2 - 1)
        let target = SIMD2(min(1, max(-1, point.x)), min(1, max(-1, point.y))) * Self.pressStrength
        if press == .zero {
            withAnimation(.appTouchDown) { press = target }
        } else if abs(target.x - press.x) >= 0.015 || abs(target.y - press.y) >= 0.015 {
            press = target
        }
    }

    /// The finger lifted or the touch became a scroll. Callers animate it back
    /// with `appCard`, the stack's own follow-through.
    func release() {
        press = .zero
    }

    @ObservationIgnored private let manager = CMMotionManager()
    @ObservationIgnored private var rest: SIMD2<Double>?
    @ObservationIgnored private var smoothed = SIMD2<Double>(0, 0)
    @ObservationIgnored private var wantsRunning = false
    @ObservationIgnored private var isScrolling = false
    @ObservationIgnored private var powerTask: Task<Void, Never>?
    private(set) var isRunning = false

    init() {
        powerTask = Task { @MainActor [weak self] in
            for await _ in NotificationCenter.default.notifications(named: .NSProcessInfoPowerStateDidChange) {
                guard let self else { break }
                self.setRunning(self.wantsRunning)
            }
        }
    }

    deinit {
        powerTask?.cancel()
    }

    /// Pauses motion updates during scroll without mutating view `@State`.
    func setScrolling(_ scrolling: Bool) {
        guard isScrolling != scrolling else { return }
        isScrolling = scrolling
        updateRunningState()
    }

    /// Starts or stops the updates; calling it again with the same value does nothing.
    func setRunning(_ running: Bool) {
        wantsRunning = running
        if !running { release() }
        updateRunningState()
    }

    private func updateRunningState() {
        let allowed = wantsRunning && !isScrolling && manager.isDeviceMotionAvailable && !ProcessInfo.processInfo.isLowPowerModeEnabled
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
            if x != 0 || y != 0 {
                if UIAccessibility.isReduceMotionEnabled {
                    x = 0; y = 0
                } else {
                    withAnimation(.appCard) { x = 0; y = 0 }
                }
            }
        }
    }

    private func take(_ gravity: SIMD2<Double>) {
        guard isRunning else { return }
        let step = Self.step(gravity: gravity, rest: rest, smoothed: smoothed)
        rest = step.rest
        smoothed = step.smoothed
        if step.shown.x != x { x = step.shown.x }
        if step.shown.y != y { y = step.shown.y }
    }

    /// One update, pure so it can be tested: the rest position drifts toward the
    /// hand (about 7 s to settle on a new grip), the offset from it is scaled so
    /// ±0.25 g is a full tilt and clamped, then low-passed. `shown` is rounded to
    /// 1/50 so tiny tremors don't redraw.
    static func step(gravity: SIMD2<Double>, rest: SIMD2<Double>?, smoothed: SIMD2<Double>)
        -> (rest: SIMD2<Double>, smoothed: SIMD2<Double>, shown: SIMD2<Double>) {
        let start = rest ?? gravity
        let newRest = start + (gravity - start) * 0.005
        let offset = (gravity - newRest) / 0.25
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
        let x = reduceMotion ? 0 : (tilt?.leanX ?? 0)
        let y = reduceMotion ? 0 : (tilt?.leanY ?? 0)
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
        let x = reduceMotion ? 0 : (tilt?.leanX ?? 0)
        let y = reduceMotion ? 0 : (tilt?.leanY ?? 0)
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
    var isEnabled = true
    @Environment(\.deviceTilt) private var tilt
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        let x = reduceMotion ? 0 : (tilt?.leanX ?? 0)
        let y = reduceMotion ? 0 : (tilt?.leanY ?? 0)
        let isLive = isEnabled && tilt?.isLive == true && !reduceMotion
        content
            .shadow(color: Palette.obsidian.opacity(isLive ? 0.10 : 0), radius: isLive ? 12 : 0, x: -x * 8, y: 4 - y * 4)
    }
}

/// Hold a finger on the view to pick it up, then move to tilt. Reports where the
/// finger is from the moment it lifts, and nil when it lets go.
///
/// The hold (`liftDelay`) is what tells a tilt from everything else on the stack:
/// a tap still opens a card, and a swipe that starts within the hold still scrolls
/// (moving more than 10 pt before it lifts gives up). Once lifted it owns the touch:
/// the page doesn't scroll under the finger, and the card under it isn't tapped on
/// release (touches are cancelled). `onLift` fires once per lift, for its haptic.
struct TouchLean: UIGestureRecognizerRepresentable {
    /// About a quarter of a second, like picking up an app icon to move it.
    static let liftDelay = 0.25
    var isEnabled = true
    let onLift: @MainActor () -> Void
    let onChange: @MainActor (CGPoint?) -> Void

    func makeUIGestureRecognizer(context: Context) -> UILongPressGestureRecognizer {
        let recognizer = UILongPressGestureRecognizer()
        recognizer.minimumPressDuration = Self.liftDelay
        recognizer.allowableMovement = 10
        recognizer.cancelsTouchesInView = true
        recognizer.delaysTouchesBegan = false
        recognizer.delaysTouchesEnded = false
        recognizer.delegate = context.coordinator
        recognizer.isEnabled = isEnabled
        return recognizer
    }

    func updateUIGestureRecognizer(_ recognizer: UILongPressGestureRecognizer, context: Context) {
        recognizer.isEnabled = isEnabled
    }

    func handleUIGestureRecognizerAction(_ recognizer: UILongPressGestureRecognizer, context: Context) {
        switch recognizer.state {
        case .began:
            onLift()
            onChange(context.converter.localLocation)
        case .changed:
            onChange(context.converter.localLocation)
        default:
            onChange(nil)
        }
    }

    func makeCoordinator(converter: CoordinateSpaceConverter) -> Coordinator {
        Coordinator()
    }

    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        /// Alongside everything while waiting (taps, the press scale, the scroll).
        /// Once lifted, not alongside a pan: the page holds still while you tilt.
        func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer,
                               shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool {
            !(gestureRecognizer.state == .began || gestureRecognizer.state == .changed) || !(other is UIPanGestureRecognizer)
        }
    }
}
