import Foundation

/// Shared layout constants. Horizontal page margins come from the system
/// (`.padding(.horizontal)` and list insets, 16 pt on iPhone), not from here.
enum Metrics {
    /// Gap between the big blocks on a scrolling page.
    static let sectionSpacing = 28.0
    /// Gap between rows inside a block.
    static let rowSpacing = 12.0
    static let groupedHorizontal = 16.0
    static let groupedVertical = 12.0
    static let groupedRowVertical = 10.0
    static let rowTextSpacing = 2.0
    static let rowIconSize = 36.0
    static let textLeadingInset = rowIconSize + rowSpacing
    /// Corner radius for content cards and tiles.
    static let cardRadius = 22.0
    static let cardPressedScale = 0.985
    /// Corner radius for small tiles and keypad keys.
    static let tileRadius = 16.0
    /// Line height for paragraphs (two lines or more). Headlines stay tight at 1.05–1.1.
    static let readingLineHeight = 1.3
    /// Small labels on a card face, like the currency code. Concentric with a card's 22 at a ~14 pt inset.
    static let chipRadius = 8.0
    /// The 36 pt icon tile at the start of a payment row.
    static let iconTileRadius = 12.0
    /// Colour swatches in legends and lists.
    static let swatchRadius = 3.0
    /// Bars and slices in charts.
    static let chartMarkRadius = 4.0
    /// Main buttons are 56 pt tall (spec rule 1).
    static let primaryButtonHeight = 56.0
    /// Apple's minimum tap target.
    static let minTapTarget = 44.0
    /// How long the Undo accessory stays after a save.
    static let undoWindow = Duration.seconds(5)
}
