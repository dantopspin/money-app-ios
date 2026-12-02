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
