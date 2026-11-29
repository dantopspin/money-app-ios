import SwiftUI

/// What we heard, or what went wrong, in plain words.
struct TranscriptView: View {
    let capture: SpeechCapture

    var body: some View {
        Group {
            switch capture.status {
            case .denied:
                Label("Turn on Microphone and Speech Recognition in Settings, or type it below.", systemImage: "mic.slash")
                    .foregroundStyle(Palette.careText)
            case .unavailable:
                Label("Speech isn't available right now. Type it below instead.", systemImage: "mic.slash")
                    .foregroundStyle(Palette.careText)
            case .failed(let message):
                Label("\(message) Type it instead?", systemImage: "exclamationmark.bubble")
                    .foregroundStyle(Palette.careText)
            case .idle, .listening:
                Text(capture.transcript.isEmpty ? placeholder : capture.transcript)
                    .foregroundStyle(capture.transcript.isEmpty ? .secondary : .primary)
                    .contentTransition(.opacity)
            }
        }
        .font(.rowTitle)
        .multilineTextAlignment(.center)
        .frame(maxWidth: .infinity)
        .animation(.appSmooth, value: capture.transcript)
    }

    private var placeholder: String {
        capture.isListening ? String(localized: "Listening…") : String(localized: "Tap the mic and say what you spent.")
    }
}
