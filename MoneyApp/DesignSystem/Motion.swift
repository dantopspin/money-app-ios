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
    /// Button press in and out: 0.15 s, no bounce.
    static let appPress = Animation.spring(duration: 0.15, bounce: 0)
    /// Small state changes: toggles, selection, a number updating after a save.
    static let appSnappy = Animation.spring(duration: 0.22, bounce: 0)
    /// Things appearing, leaving or moving: rows, empty states, the ring fill.
    static let appSmooth = Animation.spring(duration: 0.3, bounce: 0)
    /// A glass control morphing into a menu and back (the + menu): one piece of glass
    /// changing shape, so slightly longer than a state change, still no bounce.
    static let appMorph = Animation.spring(duration: 0.32, bounce: 0)
    /// Follow-through after a gesture (card stack). A touch of bounce sells the physics.
    static let appCard = Animation.spring(duration: 0.35, bounce: 0.12)
    /// Rare good moments: plan ready, all checked.
    static let appCelebrate = Animation.spring(duration: 0.4, bounce: 0.15)
    /// Once per install: the onboarding ring and result reveal.
    static let appHero = Animation.spring(duration: 0.7, bounce: 0)
    /// A hold-to-confirm fill. Linear on purpose: it is a timer, so its speed
    /// has to match the time left exactly.
    static func appHold(_ duration: Duration) -> Animation {
        .linear(duration: duration / .seconds(1))
    }
}

extension AnyTransition {
    /// Enter and leave with a short rise, never from far away and never from scale 0.
    static var appRise: AnyTransition {
        .opacity.combined(with: .offset(y: 8)).combined(with: .scale(scale: 0.98))
    }
}
