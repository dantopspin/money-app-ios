import SwiftUI

/// Card colours. The first four are brand colours; the rest are muted so a deck
/// of cards still reads as one app. Every pair passes 4.5:1 for the balance text.
extension Card.Tint {
    var background: Color {
        switch self {
        case .violet: Palette.violet
        case .ink: Palette.obsidian
        case .lavender: Palette.lavender
        case .bone: Palette.bone
        case .mint: Color(red: 0.06, green: 0.45, blue: 0.31)
        case .ocean: Color(red: 0.13, green: 0.36, blue: 0.75)
        case .sun: Color(red: 0.96, green: 0.76, blue: 0.29)
        case .berry: Color(red: 0.62, green: 0.16, blue: 0.36)
        }
    }

    var foreground: Color {
        switch self {
        case .ink, .mint, .ocean, .berry: .white
        // These two go dark in Dark Mode, so their words have to turn light with them.
        case .lavender, .bone: Palette.ink
        case .violet, .sun: Color(red: 0.06, green: 0.06, blue: 0.06)
        }
    }

    /// The green and blue cards need more opacity than the other tints
    /// to keep a comfortable 4.5:1 contrast margin.
    var secondaryForeground: Color {
        foreground.opacity(self == .mint || self == .ocean ? 0.9 : 0.82)
    }

    /// Full-opacity foreground when Increase Contrast is enabled so darkened high-contrast
    /// tints (such as Violet) stay above WCAG AA 4.5:1.
    func secondaryForeground(increasedContrast: Bool) -> Color {
        increasedContrast ? foreground : secondaryForeground
    }

    var border: Color {
        self == .bone ? Palette.ink.opacity(0.12) : .clear
    }

    var title: LocalizedStringResource {
        switch self {
        case .violet: "Violet"
        case .ink: "Black"
        case .lavender: "Lavender"
        case .bone: "Bone"
        case .mint: "Green"
        case .ocean: "Blue"
        case .sun: "Yellow"
        case .berry: "Berry"
        }
    }
}

extension Card.Tint {
    /// Tone away from the text luminance. Increased Contrast keeps the tested base.
    func surfaceGradient(increasedContrast: Bool) -> LinearGradient {
        let toned = surfaceEndColor(increasedContrast: increasedContrast)
        return LinearGradient(colors: [background, toned], startPoint: .topLeading, endPoint: .bottomTrailing)
    }

    /// The sheen's crest is the original tint, with the flanks shaded away
    /// from foreground luminance. Unlike a white overlay on white text, both
    /// endpoints stay inside the contrast-tested range.
    func surfaceSheenColor(dark: Bool) -> Color {
        let darkText = self == .violet || self == .sun
        let adaptive = self == .bone || self == .lavender
        let overlay = adaptive ? Palette.inkInverse : (darkText ? Palette.onObsidian : Palette.obsidian)
        return background.mix(with: overlay, by: dark ? 0.07 : 0.055, in: .device)
    }

    func surfaceSheen(dark: Bool, increasedContrast: Bool) -> LinearGradient {
        let shoulder = increasedContrast ? Color.clear : surfaceSheenColor(dark: dark)
        return LinearGradient(stops: [
            .init(color: .clear, location: 0),
            .init(color: shoulder, location: 0.24),
            .init(color: .clear, location: 0.43),
            .init(color: shoulder, location: 0.64),
            .init(color: .clear, location: 1)
        ], startPoint: .topLeading, endPoint: .bottomTrailing)
    }

    func surfaceEndColor(increasedContrast: Bool) -> Color {
        let darkText = self == .violet || self == .sun
        let adaptive = self == .bone || self == .lavender
        let overlay = adaptive ? Palette.inkInverse : (darkText ? Palette.onObsidian : Palette.obsidian)
        return background.mix(with: overlay, by: increasedContrast ? 0 : 0.085, in: .device)
    }
}

extension EnvironmentValues {
    @Entry var cardSurfacePressed = false
}

/// Shared contact and ambient shadow. Only the surface, not the text, casts it.
struct CardElevation: ViewModifier {
    @Environment(\.colorScheme) private var scheme
    @Environment(\.cardSurfacePressed) private var pressed
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    var compact = false

    func body(content: Content) -> some View {
        let dark = scheme == .dark
        let down = pressed && !reduceMotion
        let contact: Double = dark ? 0.44 : 0.23
        let ambient: Double = dark ? 0.32 : 0.15
        content
            .animation(reduceMotion ? nil : (down ? .appTouchDown : .appRelease)) { surface in
                surface
                    .shadow(color: Palette.obsidian.opacity(contact), radius: down ? 1 : 4, y: down ? 1 : 3)
                    .shadow(color: Palette.obsidian.opacity(ambient), radius: down ? 3 : (compact ? 9 : 14), y: down ? 1 : (compact ? 5 : 8))
            }
    }
}

/// Shared finish for physical cards. The Today stack uses the same gradient
/// and highlight on its independently transformed shape.
struct CardSurfaceStyle: ViewModifier {
    let tint: Card.Tint
    var radius = Metrics.cardRadius
    @Environment(\.colorScheme) private var scheme
    @Environment(\.colorSchemeContrast) private var contrast

    static var highlight: LinearGradient {
        LinearGradient(stops: [.init(color: Color.white.opacity(0.32), location: 0), .init(color: .clear, location: 0.38), .init(color: Palette.obsidian.opacity(0.18), location: 1)], startPoint: .topLeading, endPoint: .bottomTrailing)
    }

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        content
            .background {
                shape
                    .fill(tint.surfaceGradient(increasedContrast: contrast == .increased))
                    .overlay {
                        shape.fill(tint.surfaceSheen(dark: scheme == .dark, increasedContrast: contrast == .increased))
                    }
                    .modifier(CardElevation(compact: radius == Metrics.tileRadius))
            }
            .overlay {
                shape.strokeBorder(tint.border, lineWidth: 0.5)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            }
            .overlay {
                shape.strokeBorder(Self.highlight, lineWidth: 1)
                    .opacity(contrast == .increased ? 0 : 1)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            }
    }
}
