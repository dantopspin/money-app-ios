import SwiftUI

extension View {
    /// Plays the tour over the whole screen, toolbar and tab bar included.
    /// `onFinish` runs whether the person finishes or skips.
    func tourOverlay(
        _ model: TourModel,
        isPresented: Binding<Bool>,
        onFinish: @escaping @MainActor () -> Void
    ) -> some View {
        fullScreenCover(isPresented: isPresented, onDismiss: onFinish) {
            TourOverlay(model: model)
                .ignoresSafeArea()
                .presentationBackground(.clear)
                // Fade in place instead of sliding up from the bottom.
                .navigationTransition(.crossFade)
        }
    }
}

/// Based on Kavsoft's HView, adapted: stops come from an environment model instead
/// of a dictionary binding, the card is ours (not a system popover), app tokens,
/// Reduce Motion, VoiceOver announcements, and the order may have gaps.
private struct TourOverlay: View {
    let model: TourModel
    @State private var index = 0
    @State private var isShown = false
    @State private var screen: CGSize = .zero
    @AccessibilityFocusState private var isCardFocused: Bool
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var stops: [TourStop] { model.orderedStops }
    private var stop: TourStop? { stops.indices.contains(index) ? stops[index] : nil }

    var body: some View {
        ZStack {
            dimmer
            if let stop, let frame = model.frame(for: stop) {
                card(for: stop, isLast: index == stops.count - 1)
                    .padding(.horizontal, 16)
                    .padding(cardEdge(for: frame), cardInset(for: frame))
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: cardEdge(for: frame) == .top ? .top : .bottom)
                    .id(index)
                    .transition(reduceMotion ? .opacity : .appRise)
            }
        }
        .opacity(isShown ? 1 : 0)
        .onGeometryChange(for: CGSize.self) { $0.size } action: { screen = $0 }
        .task {
            guard !stops.isEmpty else { return dismiss() }
            withAnimation(.appSmooth) { isShown = true }
            announce()
        }
        .haptic(.selection, trigger: index)
    }

    // MARK: The dim layer with a hole

    private var dimmer: some View {
        Rectangle()
            .fill(Palette.obsidian.opacity(0.62))
            .mask {
                Rectangle()
                    .overlay(alignment: .topLeading) {
                        if let stop, let frame = model.frame(for: stop) {
                            stop.shape.shape
                                .frame(width: frame.width + stop.inset * 2, height: frame.height + stop.inset * 2)
                                .offset(x: frame.minX - stop.inset, y: frame.minY - stop.inset)
                                .blendMode(.destinationOut)
                        }
                    }
                    .compositingGroup()
            }
            .animation(reduceMotion ? nil : .appSmooth, value: index)
            .accessibilityHidden(true)
    }

    // MARK: The card

    private func card(for stop: TourStop, isLast: Bool) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("\(index + 1) of \(stops.count)")
                .font(.caption)
                .foregroundStyle(Palette.iron)
            VStack(alignment: .leading, spacing: 6) {
                Text(stop.title)
                    .font(.sectionTitle)
                    .foregroundStyle(Palette.ink)
                    .accessibilityAddTraits(.isHeader)
                    .accessibilityFocused($isCardFocused)
                Text(stop.message)
                    .font(.rowDetail)
                    .foregroundStyle(Palette.iron)
                    .fixedSize(horizontal: false, vertical: true)
            }
            HStack {
                Button("Skip", action: finish)
                    .buttonStyle(.plain)
                    .font(.rowTitle)
                    .foregroundStyle(Palette.iron)
                    .frame(minHeight: Metrics.minTapTarget)
                    .opacity(isLast ? 0 : 1)
                    .accessibilityHidden(isLast)
                Spacer(minLength: 0)
                Button(isLast ? LocalizedStringKey("Done") : "Next", action: isLast ? finish : next)
                    .buttonStyle(.glassProminent)
                    .buttonBorderShape(.capsule)
                    .font(.buttonLabel)
                    .tint(Palette.violetText)
            }
        }
        .padding(20)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Palette.paper, in: .rect(cornerRadius: Metrics.cardRadius))
        .accessibilityElement(children: .contain)
        .accessibilityAddTraits(.isModal)
    }

    /// The card sits on the side of the highlight with more room.
    private func cardEdge(for frame: CGRect) -> Edge.Set {
        frame.midY > screen.height / 2 ? .bottom : .top
    }

    private func cardInset(for frame: CGRect) -> CGFloat {
        let gap = (stop?.inset ?? 0) + 16
        return frame.midY > screen.height / 2
            ? screen.height - frame.minY + gap
            : frame.maxY + gap
    }

    // MARK: Actions

    private func next() {
        withAnimation(reduceMotion ? nil : .appSmooth) { index += 1 }
        announce()
    }

    private func finish() {
        withAnimation(.appSmooth) { isShown = false } completion: {
            dismiss()
        }
    }

    /// Moves VoiceOver to the card so each stop is read when it appears.
    private func announce() {
        isCardFocused = true
    }
}
