import SwiftUI

/// Types a line letter by letter with a blinking caret, holds it, erases it,
/// then types the next. Letters land with tiny pauses, like a person typing,
/// and the line stays centred as it grows.
///
/// Decorative: hidden from VoiceOver, so put the real message in a static view
/// beside it. With Reduce Motion it shows the first line, still, with no blink.
/// No haptics: a tick per letter on a loop is noise.
///
/// Adapted from Balaji Venkatesh's TypeWriter text effect (TextRenderer + CustomAnimation).
struct TypewriterText: View {
    let lines: [LocalizedStringResource]
    var font: Font = .sectionTitle
    var color: Color = Palette.violetText

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase
    @ScaledMetric(relativeTo: .title3) private var caretHeight = 22.0
    @State private var index = 0
    @State private var progress = 0.0

    /// Seconds per letter while typing, and while erasing.
    private let perLetter = 0.055
    private let erasePerLetter = 0.02
    private let hold = 1.4
    private let gap = 0.35

    var body: some View {
        let caretWidth = 2.5
        let isStill = reduceMotion

        HStack(alignment: .center, spacing: 2) {
            Text(lines[index])
                .font(font)
                .foregroundStyle(color)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .textRenderer(TypingRenderer(progress: progress))
                // Typed letters slide right so they always end at the caret.
                .visualEffect { [progress] content, proxy in
                    content.offset(x: proxy.size.width * (1 - progress))
                }

            Caret(width: caretWidth, height: caretHeight, color: color, blinks: !isStill)
        }
        // Keep what's visible centred while the line grows.
        .visualEffect { [progress] content, proxy in
            content.offset(x: -(proxy.size.width - caretWidth) / 2 * (1 - progress))
        }
        .accessibilityHidden(true)
        .task(id: scenePhase == .active && !isStill) {
            await run()
        }
    }

    private func run() async {
        guard scenePhase == .active, !reduceMotion, !lines.isEmpty else {
            index = 0
            progress = 1
            return
        }
        progress = 0
        try? await Task.sleep(for: .seconds(0.5))
        while !Task.isCancelled {
            let count = String(localized: lines[index]).count
            let typing = Double(count) * perLetter
            withAnimation(.typing(letters: count, duration: typing, pause: 0.6)) { progress = 1 }
            try? await Task.sleep(for: .seconds(typing + hold))
            guard !Task.isCancelled else { return }

            let erasing = Double(count) * erasePerLetter
            withAnimation(.typing(letters: count, duration: erasing, pause: 0)) { progress = 0 }
            try? await Task.sleep(for: .seconds(erasing + gap))
            guard !Task.isCancelled else { return }
            index = (index + 1) % lines.count
        }
    }
}

private struct Caret: View {
    let width: Double
    let height: Double
    let color: Color
    let blinks: Bool

    var body: some View {
        Capsule()
            .fill(color)
            .frame(width: width, height: height)
            // Blinks with a motion token rather than keyframes (README › Motion rules).
            .phaseAnimator(blinks ? [1.0, 0.0] : [1.0]) { content, opacity in
                content.opacity(opacity)
            } animation: { opacity in
                opacity == 0 ? .appSnappy.delay(0.45) : .appSnappy.delay(0.15)
            }
    }
}

/// Draws only the letters `progress` has reached.
private struct TypingRenderer: TextRenderer {
    var progress: Double

    var animatableData: Double {
        get { progress }
        set { progress = newValue }
    }

    func draw(layout: Text.Layout, in context: inout GraphicsContext) {
        let slices = layout.flatMap { $0 }.flatMap { $0 }
        for (index, slice) in slices.enumerated() {
            let reached = progress * Double(slices.count) - Double(index)
            guard reached >= 0.5 else { continue }
            context.draw(slice)
        }
    }
}

/// Moves `progress` one letter at a time. Each letter waits for `pause` of its
/// slot, then lands, which reads as typing rather than a smooth wipe.
private struct TypingAnimation: CustomAnimation {
    let letters: Int
    let duration: TimeInterval
    let pause: Double

    nonisolated func animate<V: VectorArithmetic>(value: V, time: TimeInterval, context: inout AnimationContext<V>) -> V? {
        guard time <= duration, letters > 0, duration > 0 else { return nil }
        let count = Double(letters)
        let position = time / duration * count
        let letter = position.rounded(.down)
        let within = position - letter
        let step = within < pause ? 0 : (within - pause) / (1 - pause)
        return value.scaled(by: (letter + step) / count)
    }
}

private extension Animation {
    static func typing(letters: Int, duration: TimeInterval, pause: Double) -> Animation {
        Animation(TypingAnimation(letters: letters, duration: duration, pause: pause))
    }
}

#Preview {
    TypewriterText(lines: ["How much can I spend today?", "Is rent covered?"])
}
