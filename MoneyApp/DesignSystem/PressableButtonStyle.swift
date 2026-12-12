import SwiftUI

/// Spec rule: every tap reacts on finger-down with a 0.97 scale and a light haptic.
/// With Reduce Motion on, the press dims instead of scaling.
struct PressableButtonStyle: ButtonStyle {
    var pressedScale = 0.97
    var tactileCard = false
    var emitsHaptic = true
    /// Whether a disabled button fades. On by default, because most controls
    /// carry no other sign that they can't be used.
    ///
    /// Off for a control that already says so in its own drawing. A primary
    /// action waiting for something is an outline with iron text at 5.5:1;
    /// fading it to 45% takes that to 1.9:1, which is the invisible-control
    /// problem this app has already fixed once on the Welcome screen.
    var dimsWhenDisabled = true

    func makeBody(configuration: Configuration) -> some View {
        PressableLabel(
            label: configuration.label,
            isPressed: configuration.isPressed,
            pressedScale: pressedScale,
            dimsWhenDisabled: dimsWhenDisabled,
            tactileCard: tactileCard,
            emitsHaptic: emitsHaptic
        )
    }
}

private struct PressableLabel<Label: View>: View {
    let label: Label
    let isPressed: Bool
    let pressedScale: Double
    let dimsWhenDisabled: Bool
    let tactileCard: Bool
    let emitsHaptic: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.hapticsEnabled) private var hapticsEnabled
    @Environment(\.isEnabled) private var isEnabled

    var body: some View {
        let haptics = hapticsEnabled && isEnabled && emitsHaptic
        // Scoped: only the press scale and dim animate. Anything else that changes in
        // the label at the same moment (a selection colour, a symbol) keeps its own timing.
        return label
            .environment(\.cardSurfacePressed, tactileCard && isPressed && !reduceMotion)
            .animation(reduceMotion ? nil : (isPressed ? .appTouchDown : .appRelease)) { content in
                content
                    .scaleEffect(isPressed && !reduceMotion ? pressedScale : 1)
                    .opacity(isPressed && reduceMotion ? 0.72 : 1)
            }
            .opacity(isEnabled || !dimsWhenDisabled ? 1 : 0.45)
            .hoverEffect(.highlight)
            .sensoryFeedback(.impact(weight: .light), trigger: isPressed) { _, pressed in pressed && haptics }
    }
}

extension ButtonStyle where Self == PressableButtonStyle {
    static var pressable: PressableButtonStyle { PressableButtonStyle() }

    static var cardPressable: PressableButtonStyle {
        PressableButtonStyle(pressedScale: Metrics.cardPressedScale, tactileCard: true)
    }

    // The carousel already ticks on selection, including selection by scrolling.
    static var carouselCardPressable: PressableButtonStyle {
        PressableButtonStyle(pressedScale: Metrics.cardPressedScale, tactileCard: true, emitsHaptic: false)
    }

    /// For a control whose own drawing already shows it isn't available.
    static var pressableUndimmed: PressableButtonStyle { PressableButtonStyle(dimsWhenDisabled: false) }
}
