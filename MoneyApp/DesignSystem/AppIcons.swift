import SwiftUI

/// The app's icons. Ours (drawn in Design/Icons, built into custom SF Symbols by
/// `Scripts/make_symbols.py`) where we drew one; Apple's symbols for everything else.
/// They scale with the text and weight around them, like Apple's.
///
/// To go back to Apple's symbols everywhere, set `usesDrawnIcons` to false.
enum AppIcons {
    static let usesDrawnIcons = true

    /// Apple symbol name → our symbol in the asset catalog (Assets › Icons).
    private static let drawn: [String: String] = [
        "app": "money.app-frame",
        "banknote": "money.banknote",
        "bell": "money.bell",
        "bubble.left": "money.chat-bubble",
        "calendar": "money.calendar",
        "camera": "money.camera",
        "chevron.right": "money.chevron-right",
        "circle.lefthalf.filled": "money.contrast",
        "creditcard": "money.card",
        "icloud": "money.cloud",
        "iphone.radiowaves.left.and.right": "money.phone-vibrate",
        "keyboard": "money.keyboard",
        "lock": "money.lock",
        "mic": "money.mic",
        "person.2": "money.people",
        "sparkle": "money.sparkle",
        "sparkles": "money.sparkle",
        "square.and.arrow.down": "money.tray-arrow-down",
        "square.and.arrow.up": "money.tray-arrow-up",
        "star": "money.star",
        "trash": "money.trash",
        "wave.3.right": "money.contactless",
    ]

    private static let rtlFlipped: Set<String> = [
        "chevron.right",
        "bubble.left",
        "wave.3.right",
    ]

    static func drawnName(for systemName: String) -> String? {
        usesDrawnIcons ? drawn[systemName] : nil
    }

    static func flipsForRTL(_ systemName: String) -> Bool {
        rtlFlipped.contains(systemName)
    }
}

extension Image {
    /// An icon by its Apple symbol name: ours when we drew one, Apple's otherwise.
    static func app(_ systemName: String) -> Image {
        if let name = AppIcons.drawnName(for: systemName) {
            return Image(name)
        }
        return Image(systemName: systemName)
    }
}
