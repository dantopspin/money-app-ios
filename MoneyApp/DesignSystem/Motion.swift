import SwiftUI

/// The app's motion tokens. Use these; never a raw `.spring`, `.easeIn` or default
/// `withAnimation {}` (iOS's default is about 0.5 s, which feels slow).
///
/// Rules (Emil Kowalski, adapted to SwiftUI):
/// - **Frequency decides motion.** Things done many times a day (typing an amount,
///   picking a category, stepping chart periods) change instantly. The press scale
///   and the haptic are the feedback.
/// - **Every animation has a job:** feedback, spatial context or a state change.
/// - **Under 300 ms** for standard UI. Only once-per-install onboarding reveals
///   (`appHero`) go longer.
/// - **No ease-in, ever.** Springs start at full speed, like a strong ease-out, and
///   keep their velocity when interrupted, so every animation can be reversed mid-flight.
/// - **Transform and opacity only.** Don't animate whole lists or layouts; animate
///   the row or element that changed.
/// - Test with Simulator → Debug → Slow Animations, then look again the next day.
extension Animation {
    /// Quick contact, then a slightly softer return. Keep the original
    /// pulse for continuous inputs such as the microphone level.
    static let appTouchDown = Animation.spring(duration: 0.10, bounce: 0)
    static let appRelease = Animation.spring(duration: 0.16, bounce: 0)
    static let appPress = Animation.spring(duration: 0.15, bounce: 0)
    /// Small state changes: toggles, selection, a number updating after a save.
    static let appSnappy = Animation.spring(duration: 0.22, bounce: 0)
    /// Things appearing, leaving or moving: rows, empty states, the ring fill.
    static let appSmooth = Animation.spring(duration: 0.3, bounce: 0)
    /// A glass control morphing into a menu and back (the + menu): one piece of glass
    /// changing shape, so slightly longer than a state change, still no bounce.
    static let appMorph = Animation.spring(duration: 0.32, bounce: 0)
    /// One whole screen handing over to the next (onboarding steps): 0.4 s, no bounce.
    /// The shared heroes ride on it, so it sets the pace of every flight between steps.
    static let appStep = Animation.spring(duration: 0.4, bounce: 0)
    /// A container opening out of the thing that stood for it: the calendar tile into
    /// the calendar, your money dividing into days. 0.45 s, a trace of bounce.
    static let appExpand = Animation.spring(duration: 0.45, bounce: 0.08)
    /// Follow-through after a gesture (card stack). A touch of bounce sells the physics.
    static let appCard = Animation.spring(duration: 0.35, bounce: 0.12)
    /// Rare good moments: plan ready, all checked.
    static let appCelebrate = Animation.spring(duration: 0.4, bounce: 0.15)
    /// Once per install: the onboarding result reveal (your daily number landing).
    static let appHero = Animation.spring(duration: 0.7, bounce: 0)
    /// A hold-to-confirm fill. Linear on purpose: it is a timer, so its speed
    /// has to match the time left exactly.
    static func appHold(_ duration: Duration) -> Animation {
        .linear(duration: duration / .seconds(1))
    }
}

extension Animation {
    /// Runs `body` in this animation and returns once it has logically finished.
    /// Sequences (the onboarding reveal) step on completion, not on sleeps that can
    /// drift out of step with the springs. Cancel the calling task to stop the sequence.
    ///
    /// If SwiftUI never calls the completion (it can skip it when the view goes away
    /// mid-flight), it carries on after 2.5 s, longer than any token plus its delay,
    /// so a sequence can't stall with today's number still hidden.
    @MainActor
    func run(_ body: () -> Void) async {
        let gate = ResumeOnce()
        await withTaskCancellationHandler {
            await withCheckedContinuation { (done: CheckedContinuation<Void, Never>) in
                gate.install(done)
                guard !Task.isCancelled, !gate.isResumed else { gate.resume(); return }
                gate.fallback = Task { @MainActor in
                    do { try await Task.sleep(for: .seconds(2.5)) } catch { return }
                    gate.resume()
                }
                withAnimation(self, completionCriteria: .logicallyComplete, body) {
                    gate.resume()
                }
            }
        } onCancel: {
            Task { @MainActor in gate.resume() }
        }
    }
}

/// Resumes `run`'s continuation exactly once: on completion or the fallback, first wins.
@MainActor
private final class ResumeOnce {
    private var continuation: CheckedContinuation<Void, Never>?
    var fallback: Task<Void, Never>?
    private(set) var isResumed = false

    func install(_ done: CheckedContinuation<Void, Never>) {
        if isResumed { done.resume() } else { continuation = done }
    }

    func resume() {
        guard !isResumed else { return }
        isResumed = true
        fallback?.cancel()
        fallback = nil
        let done = continuation
        continuation = nil
        done?.resume()
    }
}

extension AnyTransition {
    /// Enter and leave with a short rise, never from far away and never from scale 0.
    /// With Reduce Motion it's a plain fade: the check is inside the transition, so
    /// every caller gets it without its own `reduceMotion ?` branch.
    static var appRise: AnyTransition { AnyTransition(AppRise()) }

    /// A larger rise for things that come up from a bar (Undo, notices).
    static func appRise(distance: CGFloat, scale: CGFloat = 1) -> AnyTransition {
        AnyTransition(AppRise(distance: distance, scale: scale))
    }
}

struct AppRise: Transition {
    var distance: CGFloat = 8
    var scale: CGFloat = 0.98

    func body(content: Content, phase: TransitionPhase) -> some View {
        content.modifier(AppRiseEffect(isIdentity: phase.isIdentity, distance: distance, scale: scale))
    }
}

private struct AppRiseEffect: ViewModifier {
    let isIdentity: Bool
    let distance: CGFloat
    let scale: CGFloat
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        let moves = !isIdentity && !reduceMotion
        content
            .opacity(isIdentity ? 1 : 0)
            .scaleEffect(moves ? scale : 1)
            .offset(y: moves ? distance : 0)
    }
}

#if DEBUG
extension Animation {
    static func labSpring(duration: Double, bounce: Double) -> Animation {
        .spring(duration: duration, bounce: bounce)
    }
}
#endif
