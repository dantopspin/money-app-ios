import SwiftUI

extension View {
    /// Plays the tour over this screen, its toolbar included.
    /// Call `model.begin(visibleIn:)` first and only present when it returns true.
    /// `onFinish` runs whether the person finishes or skips.
    ///
    /// An overlay, not a full-screen cover: the stops and the highlight then share
    /// one view hierarchy and one coordinate space. (Fixed: in a cover the
    /// highlight landed ~100 pt above the number, because the cover's window
    /// coordinates didn't match the screen's.)
    func tourOverlay(
        _ model: TourModel,
        isPresented: Binding<Bool>,
        onFinish: @escaping @MainActor () -> Void
    ) -> some View {
        overlay {
            if isPresented.wrappedValue {
                TourOverlay(model: model) {
                    isPresented.wrappedValue = false
                    model.end()
                    onFinish()
                }
            }
        }
    }
}

/// Based on Kavsoft's HView, adapted: stops come from an environment model, the
/// card is ours (not a system popover), app tokens, Reduce Motion, VoiceOver focus
/// per stop, and the order may have gaps.
private struct TourOverlay: View {
    private enum OverlayPhase: Equatable {
        case hidden
        case visible
        case finishing
    }

    let model: TourModel
    let onClose: @MainActor () -> Void
    @State private var index = 0
    @State private var phase: OverlayPhase = .hidden
    /// The safe area's frame in window coordinates: the card stays inside it.
    @State private var safeFrame: CGRect = .zero
    @AccessibilityFocusState private var focusedStop: Int?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.tabBarClearance) private var tabBarClearance

    private var stops: [TourStop] { model.playlist }
    /// Always a valid index while there are stops, even if the playlist changed.
    private var current: Int { min(index, max(stops.count - 1, 0)) }
    private var stop: TourStop? { stops.isEmpty ? nil : stops[current] }
    private var isLast: Bool { current >= stops.count - 1 }

    var body: some View {
        ZStack {
            dimmer
                .ignoresSafeArea()
            cardLayer
        }
        .accessibilityAddTraits(.isModal)
        .opacity(phase == .visible ? 1 : 0)
        .task {
            if stops.isEmpty {
                onClose()
                return
            }
            withAnimation(reduceMotion ? nil : .appSmooth) { phase = .visible }
        }
        // Moves VoiceOver to each new stop's title once its card is in place.
        .task(id: current) {
            do { try await Task.sleep(for: .milliseconds(350)) } catch { return }
            focusedStop = stop?.order
        }
        .haptic(.selection, trigger: current)
        .accessibilityAction(.escape) { finish() }
    }

    /// The safe-area layer the card sits in. Its frame is read so the card can be
    /// placed against the highlight in the same coordinates.
    private var cardLayer: some View {
        let placement = self.placement
        return Color.clear
            .onGeometryChange(for: CGRect.self) { proxy in
                proxy.frame(in: .global)
            } action: { frame in
                safeFrame = frame
            }
            .overlay(alignment: placement.alignment) {
                if let stop {
                    fittedCard(for: stop, placement: placement)
                }
            }
    }

    private func fittedCard(for stop: TourStop, placement: Placement) -> some View {
        ViewThatFits(in: .vertical) {
            card(for: stop)
            ScrollView {
                card(for: stop)
            }
            .scrollBounceBehavior(.basedOnSize)
        }
        .frame(maxHeight: placement.room, alignment: placement.alignment)
        .padding(.horizontal, 16)
        .padding(placement.edge, placement.padding)
        .id(current)
        .transition(reduceMotion ? AnyTransition.opacity : AnyTransition.appRise)
    }

    // MARK: The dim layer with a hole

    private var dimmer: some View {
        Rectangle()
            .fill(Palette.obsidian.opacity(0.62))
            .mask {
                // Measured right here, where the hole is drawn: the dimmer's own origin
                // in window coordinates. (Fixed: a frame read elsewhere came back before
                // the safe-area expansion, 62 pt off, so the hole sat above the number.)
                GeometryReader { proxy in
                    let origin = proxy.frame(in: .global).origin
                    Rectangle()
                        .overlay(alignment: .topLeading) {
                            if let stop, let frame = model.frame(for: stop) {
                                stop.shape.shape
                                    .frame(width: frame.width + stop.inset * 2, height: frame.height + stop.inset * 2)
                                    .offset(x: frame.minX - origin.x - stop.inset, y: frame.minY - origin.y - stop.inset)
                                    .blendMode(.destinationOut)
                            }
                        }
                        .compositingGroup()
                }
            }
            .animation(reduceMotion ? nil : .appSmooth, value: current)
            .accessibilityHidden(true)
    }

    // MARK: Where the card goes

    private struct Placement {
        var alignment: Alignment = .bottom
        var edge: Edge.Set = .bottom
        var padding: CGFloat = 16
        var room: CGFloat = .infinity
    }

    /// Above or below the highlight, whichever side has more room inside the
    /// safe area. If neither side has enough, the card covers the bottom half.
    private var placement: Placement {
        let bottomInset = tabBarClearance
        let usableHeight = max(0, safeFrame.height - bottomInset)
        guard let stop, let frame = model.frame(for: stop), usableHeight > 0 else {
            return Placement(padding: bottomInset + 16, room: max(140, usableHeight / 2))
        }
        let gap: CGFloat = 16
        let minimum: CGFloat = 140
        let target: CGRect = frame
            .offsetBy(dx: -safeFrame.minX, dy: -safeFrame.minY)
            .insetBy(dx: -stop.inset, dy: -stop.inset)
        let above: CGFloat = target.minY - gap
        let below: CGFloat = usableHeight - target.maxY - gap
        if below >= above && below >= minimum {
            return Placement(alignment: .top, edge: .top, padding: max(target.maxY + gap, 0), room: below)
        }
        if above >= minimum {
            return Placement(alignment: .bottom, edge: .bottom, padding: max(safeFrame.height - target.minY + gap, bottomInset + 16), room: above)
        }
        return Placement(padding: bottomInset + 16, room: max(minimum, usableHeight / 2))
    }

    // MARK: The card

    private func card(for stop: TourStop) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("\(current + 1) of \(stops.count)")
                .font(.caption)
                .foregroundStyle(Palette.iron)
            VStack(alignment: .leading, spacing: 6) {
                Text(stop.title)
                    .font(.sectionTitle)
                    .foregroundStyle(Palette.ink)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityAddTraits(.isHeader)
                    .accessibilityFocused($focusedStop, equals: stop.order)
                Text(stop.message)
                    .font(.rowDetail)
                    .lineHeight(.multiple(factor: Metrics.readingLineHeight))
                    .foregroundStyle(Palette.iron)
                    .fixedSize(horizontal: false, vertical: true)
            }
            buttons
        }
        .padding(20)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Palette.paper, in: .rect(cornerRadius: Metrics.cardRadius))
        .accessibilityElement(children: .contain)
    }

    private var buttons: some View {
        // Side by side normally; stacked at accessibility text sizes so neither label is cut.
        let layout = dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8))
            : AnyLayout(HStackLayout())
        return layout {
            if !isLast {
                Button("Skip", action: finish)
                    .buttonStyle(.plain)
                    .font(.rowTitle)
                    .foregroundStyle(Palette.iron)
                    .frame(minHeight: Metrics.minTapTarget)
            }
            Spacer(minLength: 0)
            Button {
                if isLast { finish() } else { next() }
            } label: {
                isLast ? Text("Done") : Text("Next")
            }
                .buttonStyle(.glassProminent)
                .buttonBorderShape(.capsule)
                .font(.buttonLabel)
                .tint(Palette.violetText)
        }
        .disabled(phase == .finishing)
    }

    // MARK: Actions

    private func next() {
        guard phase == .visible else { return }
        guard current < stops.count - 1 else { return finish() }
        withAnimation(reduceMotion ? nil : .appSmooth) { index = current + 1 }
    }

    /// Safe to call twice (a double tap, or Escape during the fade).
    private func finish() {
        guard phase != .finishing else { return }
        if reduceMotion {
            phase = .finishing
            onClose()
        } else {
            withAnimation(.appSmooth) { phase = .finishing } completion: {
                onClose()
            }
        }
    }
}
