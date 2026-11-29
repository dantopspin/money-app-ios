import SwiftUI

/// The app's springs. Same duration/bounce pairs the mockups were tuned with,
/// so prototype and app move the same way.
extension Animation {
    /// Layout changes, ring fill, screen fades.
    static let appSmooth = Animation.spring(duration: 0.5, bounce: 0)
    /// Presses, toggles, number rolls.
    static let appSnappy = Animation.spring(duration: 0.4, bounce: 0.15)
    /// Celebrations: plan ready, all checked.
    static let appBouncy = Animation.spring(duration: 0.5, bounce: 0.3)
    /// Card stack moves.
    static let appCard = Animation.spring(duration: 0.5, bounce: 0.2)
}
