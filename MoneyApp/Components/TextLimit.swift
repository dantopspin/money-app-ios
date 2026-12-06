import SwiftUI

/// How long typed names and notes can be. Long enough for any real card, bill or
/// shop ("Bank of America Advantage Relationship", "Council tax, second instalment"),
/// short enough that no row, pill or strip has to cope with a paragraph.
enum TextLimit {
    static let name = 40
    static let note = 120

    /// `text` cut to `limit` characters (grapheme clusters, so an emoji or an
    /// accented letter is never split).
    static func clamped(_ text: String, to limit: Int) -> String {
        text.count > limit ? String(text.prefix(limit)) : text
    }
}

extension View {
    /// Stops a text field at `limit` characters, typing and pasting alike.
    func limitLength(_ text: Binding<String>, to limit: Int) -> some View {
        onChange(of: text.wrappedValue) { _, new in
            let clamped = TextLimit.clamped(new, to: limit)
            if clamped != new { text.wrappedValue = clamped }
        }
    }
}
