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

    var body: some View {
        label
            .scaleEffect(isPressed && !reduceMotion ? pressedScale : 1)
            .opacity(isPressed && reduceMotion ? 0.6 : 1)
            .animation(.appSnappy, value: isPressed)
            .sensoryFeedback(.impact(weight: .light), trigger: isPressed) { _, pressed in pressed }
    }
}

extension ButtonStyle where Self == PressableButtonStyle {
    static var pressable: PressableButtonStyle { PressableButtonStyle() }
}
