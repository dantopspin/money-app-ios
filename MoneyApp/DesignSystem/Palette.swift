import SwiftUI

/// Brand colours from spec v3.1 (Aave-based, contrast-fixed).
/// Every colour has a light and dark value in the asset catalog.
enum Palette {
    /// Page background behind cards: Apple's grouped background in light (#F2F2F7),
    /// unchanged from Bone in dark. Cards on it are `paper`.
    static let ground = Color("Ground")
    /// Cards, rows and controls that sit on `ground`.
    static let paper = Color("Paper")
    /// Grouped content background (cards, tiles, keypad keys).
    static let bone = Color("Bone")
    /// Ring track and selected-tile fill.
    static let lavender = Color("Lavender")
    /// Primary text and the main button.
    static let ink = Color("Ink")
    /// Text drawn on top of `ink`.
    static let inkInverse = Color("InkInverse")
    /// Dark card surface.
    static let obsidian = Color("Obsidian")
    /// Text and fills on `obsidian`, which is dark in both modes: `inkInverse` isn't
    /// for it, because that turns dark in Dark Mode.
    static let onObsidian = Color(white: 1)
    /// Text on an `onObsidian` fill. Ink's light value, in both modes.
    static let onObsidianFill = Color(red: 0x0F / 255, green: 0x0F / 255, blue: 0x10 / 255)
    /// Ring fill and accents. Not for text: fails contrast on white.
    static let violet = Color("Violet")
    /// Violet that passes 4.5:1 contrast, for links and tinted text.
    static let violetText = Color("VioletText")
    /// Secondary text.
    static let iron = Color("Iron")
    /// Disabled and hairline.
    static let ash = Color("Ash")
    /// Over budget. Status colour only.
    static let over = Color("Over")
    /// "Check this" and warnings. Status colour only.
    static let care = Color("Care")
    static let careText = Color("CareText")
    /// Money in and confirmations. Status colour only.
    static let ok = Color("OK")
    /// Today's front card. A deeper violet than `violetText`, and it stays deep in
    /// Dark Mode, so white words clear 4.5:1 (7:1 with Increase Contrast) in every mode.
    static let todayCard = Color("TodayCard")
    /// Words on `todayCard`: white in both modes.
    static let onTodayCard = Color(white: 1)
    /// Secondary words on `todayCard` (the currency symbol, captions). 4.8:1 at worst;
    /// Increase Contrast uses `onTodayCard` instead.
    static let onTodayCardSecondary = Color(white: 1, opacity: 0.85)
}
