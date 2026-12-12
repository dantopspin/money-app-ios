import SwiftUI

extension EnvironmentValues {
    /// Mirrors the Settings toggle. Set once at the root.
    @Entry var hapticsEnabled = true
}

/// `sensoryFeedback` that respects the app's Haptics setting and optional transition predicate.
struct HapticModifier<Trigger: Equatable>: ViewModifier {
    let feedback: SensoryFeedback
    let trigger: Trigger
    let condition: (Trigger, Trigger) -> Bool
    @Environment(\.hapticsEnabled) private var isEnabled

    func body(content: Content) -> some View {
        let enabled = isEnabled
        let shouldFire = condition
        return content.sensoryFeedback(feedback, trigger: trigger) { old, new in
            enabled && shouldFire(old, new)
        }
    }
}

extension View {
    func haptic<Trigger: Equatable>(_ feedback: SensoryFeedback, trigger: Trigger) -> some View {
        modifier(HapticModifier(feedback: feedback, trigger: trigger, condition: { _, _ in true }))
    }

    func haptic<Trigger: Equatable>(
        _ feedback: SensoryFeedback,
        trigger: Trigger,
        condition: @escaping (Trigger, Trigger) -> Bool
    ) -> some View {
        modifier(HapticModifier(feedback: feedback, trigger: trigger, condition: condition))
    }
}
