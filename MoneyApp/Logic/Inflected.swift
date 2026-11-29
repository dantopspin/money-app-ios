import Foundation

/// A localized string with automatic grammar agreement applied
/// ("1 card" / "2 cards"). `String(localized:)` alone leaves the ^[…] markup in.
func inflected(_ value: String.LocalizationValue) -> String {
    String(AttributedString(localized: value).characters)
}
