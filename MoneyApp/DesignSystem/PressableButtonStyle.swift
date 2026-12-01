import SwiftUI

/// Spec rule: every tap reacts on finger-down with a 0.97 scale and a light haptic.
/// With Reduce Motion on, the press dims instead of scaling.
struct PressableButtonStyle: ButtonStyle {
    var pressedScale = 0.97

    func makeBody(configuration: Configuration) -> some View {
        PressableLabel(label: configuration.label, isPressed: configuration.isPressed, pressedScale: pressedScale)
    }
}

private struct PressableLabel<Label: View>: View {
    let label: Label
    let isPressed: Bool
    let pressedScale: Double
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.hapticsEnabled) private var hapticsEnabled
    @Environment(\.isEnabled) private var isEnabled

    var body: some View {
        let haptics = hapticsEnabled && isEnabled
        // Scoped: only the press scale and dim animate. Anything else that changes in
        // the label at the same moment (a selection colour, a symbol) keeps its own timing.
        return label
            .animation(.appPress) { content in
                content
                    .scaleEffect(isPressed && !reduceMotion ? pressedScale : 1)
                    .opacity(isPressed && reduceMotion ? 0.6 : 1)
            }
            .opacity(isEnabled ? 1 : 0.45)
            .hoverEffect(.highlight)
            .sensoryFeedback(.impact(weight: .light), trigger: isPressed) { _, pressed in pressed && haptics }
    }
}

extension ButtonStyle where Self == PressableButtonStyle {
    static var pressable: PressableButtonStyle { PressableButtonStyle() }
}
