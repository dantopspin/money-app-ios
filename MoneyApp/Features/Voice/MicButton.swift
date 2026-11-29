import SwiftUI

/// Big Liquid Glass mic. Breathes with your voice level while listening.
struct MicButton: View {
    let capture: SpeechCapture
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Button {
            Task { await capture.toggle() }
        } label: {
            Image(systemName: capture.isListening ? "stop.fill" : "mic.fill")
                .font(.system(size: 34, weight: .semibold))
                .foregroundStyle(capture.isListening ? Palette.inkInverse : Palette.ink)
                .contentTransition(.symbolEffect(.replace))
                .frame(width: 96, height: 96)
        }
        .buttonStyle(.pressable)
        .glassEffect(capture.isListening ? .regular.tint(Palette.ink).interactive() : .regular.interactive(), in: .circle)
        .background {
            Circle()
                .fill(Palette.violet.opacity(0.25))
                // Two scopes: the voice level follows fast; showing and hiding fades gently.
                .animation(.appPress) { $0.scaleEffect(reduceMotion ? 1 : 1 + capture.level * 0.6) }
                .animation(.appSmooth) { $0.opacity(capture.isListening ? 1 : 0) }
        }
        .accessibilityLabel(capture.isListening ? Text("Stop listening") : Text("Start listening"))
        .haptic(.impact(weight: .medium), trigger: capture.isListening)
    }
}
