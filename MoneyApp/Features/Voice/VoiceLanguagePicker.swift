import SwiftUI

/// Settings row. Qalta makes you pick this during onboarding; we default to the
/// phone's language and keep the choice here for people who speak another one.
struct VoiceLanguagePicker: View {
    @AppStorage(VoiceLanguage.storageKey) private var identifier = ""
    @Environment(\.locale) private var locale

    var body: some View {
        NavigationLink {
            List {
                Picker("Voice language", selection: $identifier) {
                    Text("Same as iPhone").tag("")
                    ForEach(VoiceLanguage.supportedIdentifiers(displayedIn: locale), id: \.self) { id in
                        Text(VoiceLanguage.name(for: id, in: locale)).tag(id)
                    }
                }
                .pickerStyle(.inline)
            }
            .navigationTitle("Voice language")
            .toolbarTitleDisplayMode(.inline)
        } label: {
            Label {
                VStack(alignment: .leading, spacing: 3) {
                    Text("Voice language")
                    Group {
                        if identifier.isEmpty {
                            Text("Same as iPhone")
                        } else {
                            Text(VoiceLanguage.name(for: identifier, in: locale))
                        }
                    }
                    .font(.rowDetail)
                    .foregroundStyle(Palette.iron)
                }
                .fixedSize(horizontal: false, vertical: true)
            } icon: { Image.app("waveform") }
            .labelStyle(.settingsRow)
        }
    }
}
