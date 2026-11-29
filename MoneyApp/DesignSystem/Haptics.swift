import SwiftUI

extension EnvironmentValues {
    /// Mirrors the Settings toggle. Set once at the root.
    @Entry var hapticsEnabled = true
}

/// `sensoryFeedback` that respects the app's Haptics setting.
struct HapticModifier<Trigger: Equatable>: ViewModifier {
    let feedback: SensoryFeedback
    let trigger: Trigger
    @Environment(\.hapticsEnabled) private var isEnabled

    func body(content: Content) -> some View {
        let enabled = isEnabled
        return content.sensoryFeedback(feedback, trigger: trigger) { _, _ in enabled }
    }
}

extension View {
    func haptic<Trigger: Equatable>(_ feedback: SensoryFeedback, trigger: Trigger) -> some View {
        modifier(HapticModifier(feedback: feedback, trigger: trigger))
    }
}
