import SwiftUI
import UIKit

/// What we heard, or what went wrong, in plain words.
struct TranscriptView: View {
    let capture: SpeechCapture
    @Environment(\.openURL) private var openURL

    var body: some View {
        Group {
            switch capture.status {
            case .denied:
                Label("Turn on Microphone and Speech Recognition in Settings, or type it below.", systemImage: "mic.slash")
                    .foregroundStyle(Palette.careText)
                Button("Open Settings") {
                    if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
                }
                .buttonStyle(.bordered)
            case .unavailable:
                Label("Speech isn't available right now. Type it below instead.", systemImage: "mic.slash")
                    .foregroundStyle(Palette.careText)
            case .failed(let message):
                Label("\(message) Type it instead?", systemImage: "exclamationmark.bubble")
                    .foregroundStyle(Palette.careText)
            case .idle, .listening:
                VStack(spacing: 8) {
                    // Live status: shows it's hearing you before any words arrive.
                    Image.app("waveform")
                        .font(.title2)
                        .foregroundStyle(Palette.violetText)
                        .symbolEffect(.variableColor.iterative.reversing, isActive: capture.isListening)
                        .opacity(capture.isListening ? 1 : 0)
                        .accessibilityHidden(true)
                    Text(capture.transcript.isEmpty ? placeholder : capture.transcript)
                        .foregroundStyle(capture.transcript.isEmpty ? Palette.iron : Palette.ink)
                }
            }
        }
        .font(.rowTitle)
        .multilineTextAlignment(.center)
        .frame(maxWidth: .infinity)
    }

    private var placeholder: String {
        capture.isListening ? String(localized: "Listening…") : String(localized: "Tap the mic and say what you spent.")
    }
}
