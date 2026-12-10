import SwiftUI
import UIKit

/// What we heard, or what went wrong, in plain words resolved in the active in-app locale.
struct TranscriptView: View {
    let capture: SpeechCapture
    @Environment(\.openURL) private var openURL
    @Environment(\.locale) private var locale

    var body: some View {
        Group {
            switch capture.status {
            case .denied:
                Label {
                    Text(Self.statusMessage(for: .denied, locale: locale))
                } icon: {
                    Image.app("mic.slash")
                }
                .foregroundStyle(Palette.careText)
                Button(AppLanguage.localized("Open Settings", locale: locale)) {
                    if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
                }
                .buttonStyle(.bordered)
            case .unavailable:
                Label {
                    Text(Self.statusMessage(for: .unavailable, locale: locale))
                } icon: {
                    Image.app("mic.slash")
                }
                .foregroundStyle(Palette.careText)
            case .interrupted:
                Label {
                    Text(Self.statusMessage(for: .interrupted, locale: locale))
                } icon: {
                    Image.app("mic.slash")
                }
                .foregroundStyle(Palette.careText)
            case .unrecognized:
                Label {
                    Text(Self.statusMessage(for: .unrecognized, locale: locale))
                } icon: {
                    Image.app("exclamationmark.bubble")
                }
                .foregroundStyle(Palette.careText)
            case .failed(let message):
                Label {
                    Text(Self.statusMessage(for: .failed(message), locale: locale))
                } icon: {
                    Image.app("exclamationmark.bubble")
                }
                .foregroundStyle(Palette.careText)
            case .idle, .listening:
                VStack(spacing: 8) {
                    // Live status: shows it's hearing you before any words arrive.
                    Image.app("waveform")
                        .font(.title2)
                        .foregroundStyle(Palette.violetText)
                        .symbolEffect(.variableColor.iterative.reversing, isActive: capture.isListening)
                        .respectsReduceMotionSymbolEffects()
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
        capture.isListening
            ? AppLanguage.localized("Listening…", locale: locale)
            : AppLanguage.localized("Tap the mic and say what you spent.", locale: locale)
    }

    static func statusMessage(for status: SpeechCapture.Status, locale: Locale) -> String {
        switch status {
        case .denied:
            AppLanguage.localized("Turn on Microphone and Speech Recognition in Settings, or type it below.", locale: locale)
        case .unavailable:
            AppLanguage.localized("Speech isn't available right now. Type it below instead.", locale: locale)
        case .interrupted:
            AppLanguage.localized("Voice capture was interrupted. Your draft is safe—tap the mic to try again or type below.", locale: locale)
        case .unrecognized:
            AppLanguage.localized("I didn't catch that. Type it below or tap the mic to try again.", locale: locale)
        case .failed(let message):
            "\(message) \(AppLanguage.localized("Type it instead?", locale: locale))"
        case .idle:
            AppLanguage.localized("Tap the mic and say what you spent.", locale: locale)
        case .listening:
            AppLanguage.localized("Listening…", locale: locale)
        }
    }
}
