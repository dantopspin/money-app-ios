import SwiftUI

/// Amounts roll digit by digit when they change because of something you did
/// elsewhere (a save, mark paid). While you're typing the number, it doesn't
/// animate, because motion on every keystroke feels like lag.
/// With Reduce Motion on, digits crossfade instead of sliding.
struct RollingNumber: ViewModifier {
    let value: Double
    let animated: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        content
            .contentTransition(reduceMotion ? .opacity : .numericText(value: value))
            .animation(animated ? .appSnappy : nil, value: value)
    }
}

extension View {
    func rollingNumber(_ value: Double, animated: Bool = true) -> some View {
        modifier(RollingNumber(value: value, animated: animated))
    }

    func rollingNumber(_ minorUnits: Int, animated: Bool = true) -> some View {
        modifier(RollingNumber(value: Double(minorUnits), animated: animated))
    }
}
