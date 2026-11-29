import Speech
import SwiftUI

enum VoiceLanguage {
    /// Empty string means "same as the phone".
    static let storageKey = "voiceLanguage"

    /// Languages this iPhone can recognise, sorted by their name in the current language.
    static func supportedIdentifiers(displayedIn locale: Locale) -> [String] {
        SFSpeechRecognizer.supportedLocales()
            .map(\.identifier)
            .sorted { name(for: $0, in: locale) < name(for: $1, in: locale) }
    }

    static func name(for identifier: String, in locale: Locale) -> String {
        locale.localizedString(forIdentifier: identifier) ?? identifier
    }
}
