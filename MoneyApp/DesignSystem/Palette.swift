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
}
