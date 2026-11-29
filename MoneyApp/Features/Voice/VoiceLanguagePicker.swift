import SwiftUI

/// Settings row. Qalta makes you pick this during onboarding; we default to the
/// phone's language and keep the choice here for people who speak another one.
struct VoiceLanguagePicker: View {
    @AppStorage(VoiceLanguage.storageKey) private var identifier = ""
    @Environment(\.locale) private var locale

    var body: some View {
        Picker(selection: $identifier) {
            Text("Same as iPhone").tag("")
            ForEach(VoiceLanguage.supportedIdentifiers(displayedIn: locale), id: \.self) { id in
                Text(VoiceLanguage.name(for: id, in: locale)).tag(id)
            }
        } label: {
            Label("Voice language", systemImage: "waveform")
        }
        .pickerStyle(.navigationLink)
    }
}
