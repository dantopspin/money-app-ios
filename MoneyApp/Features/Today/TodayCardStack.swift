import SwiftUI

/// The design board's vertical stack: All cards, then each card, overlapping so
/// each shows its top strip, like Apple Wallet. Tap one and it rises to the top,
/// its latest payments slide in under it and the rest tuck away at the bottom.
/// Tap it again, or Done, to put it back.
///
/// Motion, after Wallet: pull the page past its top and the stack fans out under
/// your finger, further apart the lower the card (it follows the scroll view's own
/// rubber band, so it settles with the system physics when you let go). A raised
/// card's payments slide out from behind it, not in from the edge of the screen.
/// Editing a card zooms its editor out of that card.
///
/// With a front card (`hero`, Today's card): every card is a strip behind it, the
/// aggregate first, and the hero sits in front at full height. The header only
/// appears while a card is raised (its name, Edit, Done); the hero steps away
/// meanwhile and comes back with the deck. Without one, the original layout:
/// the aggregate's full face on top, the cards' strips under it.
struct TodayCardStack<Hero: View>: View {
    let cards: [CardSummary]
    var flows: [UUID: CardCycleFlow] = [:]
    var isMasked = false
    let stretch: StackStretch
    let zoom: Namespace.ID
    @Binding var raised: CardFilter?
    let onNewCard: @MainActor () -> Void
    let onEdit: @MainActor (CardFilter) -> Void
    private let hero: Hero?
    /// A payment that just landed: its card dips and shows the amount, the hero gives.
    private let impact: StackImpact?
    /// The hero's own height, measured: it grows with Dynamic Type and its words.
    /// Nil until measured; the first layout uses `heroSeed` instead of a fixed guess.
    @State private var measuredHeroHeight: CGFloat?
    /// Today's card at the current text size, before it's measured: close enough that
    /// the first measurement doesn't move what's below the stack.
    @ScaledMetric(relativeTo: .body) private var heroSeed: CGFloat = 226
    private var heroHeight: CGFloat { measuredHeroHeight ?? heroSeed }
    /// Each card's own count of hits, so only the card paid from dips (a shared
    /// trigger would replay on every card whenever the hit moved between them).
    @State private var hits: [CardFilter: Int] = [:]
    @State private var heroHits = 0
    /// The pile's size, for where a finger is on it.
    @State private var pileSize: CGSize = .zero
    /// Interactive downward drag distance on the raised card (drives continuous 0...1 dismiss progress).
    @State private var dismissDragY: CGFloat = 0
    /// Continuous 3D Y-axis spin angle (degrees) for the raised individual card.
    @State private var flipAngle: Double = 0
    @State private var flipBaseAngle: Double = 0
    @State private var activeGestureAxis: CardStackPhysics.GestureAxis?
    @Environment(\.deviceTilt) private var tilt
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.locale) private var locale
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    /// Card height and the strip each stacked card shows grow with Dynamic Type, so the
    /// name and balance never clip; capped so the deck still fits a screen at AX sizes.
    @ScaledMetric(relativeTo: .body) private var scaledCardHeight: CGFloat = 196
    @ScaledMetric(relativeTo: .body) private var scaledPeek: CGFloat = 56
    /// The front card never changes draw order while fading; it cannot bleed through
    /// the selected card or its payments. No completion changes selection later.
    private var stackAnimation: Animation { reduceMotion ? .appSmooth : .appCard }
    /// Bumped once, on the first Today after onboarding: the cards rise into place one
    /// by one, the way the Card step stacked them.
    @State private var assembly = 0
    @Environment(AppRouter.self) private var router
    @Environment(MoneyStore.self) private var store
    @Environment(PurchaseManager.self) private var purchases

    private var canAddCard: Bool {
        ProFeature.additionalCards.allows(isPro: purchases.isPro, cardCount: store.cards.count)
    }

    init(
        cards: [CardSummary],
        flows: [UUID: CardCycleFlow] = [:],
        isMasked: Bool = false,
        stretch: StackStretch,
        zoom: Namespace.ID,
        raised: Binding<CardFilter?>,
        onNewCard: @escaping @MainActor () -> Void,
        onEdit: @escaping @MainActor (CardFilter) -> Void,
        impact: StackImpact? = nil,
        @ViewBuilder hero: () -> Hero
    ) {
        self.init(cards: cards, flows: flows, isMasked: isMasked, stretch: stretch, zoom: zoom,
                  raised: raised, onNewCard: onNewCard, onEdit: onEdit, impact: impact, heroView: hero())
    }

    fileprivate init(
        cards: [CardSummary],
        flows: [UUID: CardCycleFlow],
        isMasked: Bool,
        stretch: StackStretch,
        zoom: Namespace.ID,
        raised: Binding<CardFilter?>,
        onNewCard: @escaping @MainActor () -> Void,
        onEdit: @escaping @MainActor (CardFilter) -> Void,
        impact: StackImpact?,
        heroView: Hero?
    ) {
        self.cards = cards
        self.flows = flows
        self.isMasked = isMasked
        self.stretch = stretch
        self.zoom = zoom
        _raised = raised
        self.onNewCard = onNewCard
        self.onEdit = onEdit
        self.impact = impact
        hero = heroView
    }

    private var hasHero: Bool { hero != nil }
    /// Only the original layout gives the aggregate an always-full face.
    private var aggregateHasFace: Bool { hasAggregate && !hasHero }
    /// Everything in the pile, the hero included: depth, scale and fan-out count it.
    private var pileCount: Int { cards.count + (hasHero ? 1 : 0) }

    private var cardHeight: CGFloat { dynamicTypeSize.isAccessibilitySize ? max(360, scaledCardHeight * 1.30) : min(scaledCardHeight, 300) }
    private var basePeek: CGFloat { dynamicTypeSize.isAccessibilitySize ? max(104, min(scaledPeek * 1.35, 170)) : min(scaledPeek, 96) }
    /// Behind Today's card, more than four strips share four strips' height, so a
    /// long list of cards doesn't push today's number and bills off the first screen.
    /// Each still shows its name and stays one tap away; pulling the page fans them.
    private var peek: CGFloat {
        CardStackLayout.stripPeek(base: basePeek, count: cards.count, tightens: hasHero,
                                  floor: dynamicTypeSize.isAccessibilitySize ? basePeek * 0.7 : 36)
    }
    private var hasAggregate: Bool { cards.first?.id == .all }
    private var compactHeight: CGFloat { CardStackLayout.compactHeight(height: cardHeight, peek: peek) }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if !hasHero || raised != nil {
                header
                    .transition(.appRise)
            }
            StackDeckLayout(
                restHeight: restHeight,
                cardHeight: cardHeight,
                tailHeight: tuckedTail,
                isRaised: raised != nil
            ) {
                ForEach(Array(cards.enumerated()), id: \.element.id) { index, card in
                    let position = placement(of: card, index: index)
                    cardButton(card, index: index, position: position)
                        .layoutValue(key: StackDeckTop.self, value: position.top)
                        .layoutValue(key: StackDeckTucked.self, value: raised != nil && raised != card.id)
                }
                if let hero {
                    heroLayer(hero)
                        .layoutValue(key: StackDeckTop.self, value: heroTop)
                }
                if let raised {
                    let reveal = CardStackPhysics.panelReveal(progress: raiseProgress)
                    RaisedCardPayments(filter: raised, isMasked: isMasked)
                        .layoutValue(key: StackDeckPanel.self, value: true)
                        .zIndex(75)
                        .accessibilitySortPriority(75)
                        .opacity(Double(reveal))
                        .offset(y: reduceMotion ? 0 : (1 - reveal) * -18)
                        .transition(reduceMotion ? .opacity : .offset(y: -18).combined(with: .opacity))
                }
            }
            // VoiceOver reads by height in the pile: the raised card, its payments, then
            // the tucked ones (`accessibilitySortPriority` = z), not left-to-right order.
            .accessibilityElement(children: .contain)
            // Hold on the pile to pick it up, then move: it leans toward the finger,
            // and the sheen and shadow follow. Taps and swipes work as before.
            .onGeometryChange(for: CGSize.self) { $0.size } action: { pileSize = $0 }
            .gesture(TouchLean(isEnabled: tilt != nil && !reduceMotion && raised == nil && !stretch.isInteracting && !UIAccessibility.isVoiceOverRunning) {
                // Touch-down on `.cardPressable` already emits the single light haptic.
            } onChange: { location in
                guard let tilt else { return }
                if let location {
                    tilt.press(at: location, in: pileSize)
                } else {
                    withAnimation(.appCard) { tilt.release() }
                }
            })
        }
        .onAppear { assembleIfArriving() }
        .onChange(of: raised) { _, _ in
            dismissDragY = 0
            flipAngle = 0
            flipBaseAngle = 0
            activeGestureAxis = nil
            if UIAccessibility.isVoiceOverRunning {
                UIAccessibility.post(notification: .layoutChanged, argument: nil)
            }
        }
        .onChange(of: impact?.id) { _, id in
            guard id != nil, let impact else { return }
            hits[.card(impact.cardID), default: 0] += 1
            heroHits += 1
        }
    }

    private var raiseProgress: CGFloat {
        guard raised != nil else { return 0 }
        return CardStackPhysics.dismissProgress(dragY: dismissDragY)
    }

    private var header: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 8) {
                headerTitle
                Spacer(minLength: 8)
                headerControls
            }
            VStack(alignment: .leading, spacing: 8) {
                headerTitle
                HStack(spacing: 12) {
                    headerControls
                }
            }
        }
    }

    private var headerTitle: some View {
        ZStack(alignment: .leading) {
            Text(raisedName ?? AppLanguage.localized("Cards", locale: locale))
                .font(.sectionTitle)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .id(raised)
                .transition(.opacity)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .clipped()
        .animation(reduceMotion ? nil : .appSmooth, value: raised)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(raisedName ?? AppLanguage.localized("Cards", locale: locale)))
        .accessibilityAddTraits(.isHeader)
    }

    @ViewBuilder
    private var headerControls: some View {
        if let raised, raised != .all {
            Button {
                toggleFlip()
            } label: {
                Image.app("arrow.triangle.2.circlepath")
                    .font(.rowDetail)
                    .foregroundStyle(Palette.violetText)
                    .frame(minWidth: Metrics.minTapTarget, minHeight: Metrics.minTapTarget)
                    .contentShape(.rect)
            }
            .buttonStyle(.pressableAction)
            .accessibilityLabel(Text(CardStackPhysics.isBackFace(angle: flipAngle) ? "Show card front" : "Show card details"))

            Button { onEdit(raised) } label: {
                Label { Text("Edit") } icon: { Image.app("pencil") }
                    .font(.rowDetail)
                    .foregroundStyle(Palette.violetText)
                    .frame(minHeight: Metrics.minTapTarget)
            }
            .buttonStyle(.pressableAction)
        }
        Button {
            if raised == nil { onNewCard() } else { select(nil) }
        } label: {
            Group {
                if raised == nil {
                    Label { Text(canAddCard ? "Card" : "Card · Pro") } icon: { Image.app(canAddCard ? "plus" : "lock") }
                        .transition(.opacity)
                } else {
                    Text("Done")
                        .transition(.opacity)
                }
            }
            .font(.medeo(15, weight: .semibold, relativeTo: .subheadline))
            .foregroundStyle(Palette.violetText)
            .padding(.horizontal, 14)
            .frame(minHeight: 34)
            .background(Palette.lavender, in: .capsule)
            .frame(minHeight: Metrics.minTapTarget)
            .contentShape(.rect)
        }
        .buttonStyle(.pressableAction)
        .matchedTransitionSource(id: ZoomSource.card("new"), in: zoom)
        .accessibilityLabel(raised == nil ? Text(canAddCard ? "New card" : "New card · Pro") : Text("Done"))
    }

    private func toggleFlip() {
        let next = CardStackPhysics.isBackFace(angle: flipAngle) ? 0.0 : 180.0
        withAnimation(reduceMotion ? .appSmooth : .appCard) {
            flipAngle = next
            flipBaseAngle = next
        }
    }

    private func raisedCardGesture(canFlip: Bool) -> some Gesture {
        DragGesture(minimumDistance: 12, coordinateSpace: .local)
            .onChanged { value in
                let dx = value.translation.width
                let dy = value.translation.height
                if activeGestureAxis == nil {
                    activeGestureAxis = CardStackPhysics.gestureAxis(dx: dx, dy: dy)
                }
                switch activeGestureAxis {
                case .vertical:
                    dismissDragY = max(0, dy)
                case .horizontal where canFlip && !reduceMotion:
                    flipAngle = flipBaseAngle + Double(dx) * 0.85
                default:
                    break
                }
            }
            .onEnded { value in
                let axis = activeGestureAxis
                activeGestureAxis = nil
                switch axis {
                case .vertical:
                    if CardStackPhysics.shouldDismiss(dragY: value.translation.height, predictedEndY: value.predictedEndTranslation.height) {
                        withAnimation(stackAnimation) {
                            dismissDragY = 0
                            raised = nil
                        }
                    } else {
                        withAnimation(stackAnimation) {
                            dismissDragY = 0
                        }
                    }
                case .horizontal where canFlip && !reduceMotion:
                    let snapped = CardStackPhysics.snappedFlipAngle(
                        current: flipAngle,
                        predictedEndWidth: value.predictedEndTranslation.width,
                        baseAngle: flipBaseAngle
                    )
                    withAnimation(stackAnimation) {
                        flipAngle = snapped
                        flipBaseAngle = snapped
                    }
                default:
                    if dismissDragY != 0 {
                        withAnimation(stackAnimation) { dismissDragY = 0 }
                    }
                }
            }
    }

    private func cardButton(_ card: CardSummary, index: Int, position: (top: CGFloat, scale: CGFloat, z: Double)) -> some View {
        let isThisRaised = raised == card.id
        let canFlip = isThisRaised && card.id != .all
        let showingBack = canFlip && CardStackPhysics.isBackFace(angle: flipAngle)
        return Button {
            select(isThisRaised ? nil : card.id)
        } label: {
            ZStack {
                if showingBack {
                    StackCardBackFace(
                        card: card,
                        height: cardHeight,
                        flow: cycleFlow(for: card),
                        isMasked: isMasked
                    )
                    .rotation3DEffect(.degrees(reduceMotion ? 0 : 180), axis: (x: 0, y: 1, z: 0))
                } else {
                    StackCardFace(
                        card: card,
                        height: cardHeight,
                        peek: peek,
                        isExpanded: isThisRaised,
                        showsFullFace: isThisRaised || (card.id == .all && aggregateHasFace),
                        flow: cycleFlow(for: card),
                        isMasked: isMasked,
                        aggregateKeepsFace: aggregateHasFace,
                        widthScale: position.scale,
                        allowsLiveShadow: raised == nil
                    )
                }
            }
            .rotation3DEffect(
                .degrees(canFlip && !reduceMotion ? flipAngle : 0),
                axis: (x: 0, y: 1, z: 0),
                perspective: 0.45
            )
            .offset(y: isThisRaised ? dismissDragY * 0.45 : 0)
            .scaleEffect(isThisRaised ? (1 - (1 - raiseProgress) * 0.03) : 1)
        }
        .buttonStyle(.cardPressable)
        .simultaneousGesture(isThisRaised ? raisedCardGesture(canFlip: canFlip) : nil)
        .matchedTransitionSource(id: ZoomSource.card(editorID(of: card)), in: zoom)
        // Leans with the phone; deeper cards lean less. Off while raised so 3D flip never stacks transforms.
        .modifier(CardTilt(depth: isThisRaised ? 0 : max(0, pileCount - 1 - index)))
        // A payment from this card: it dips under the hit and springs back.
        .modifier(StackHit(trigger: hits[card.id, default: 0], kind: .dip, reduceMotion: reduceMotion))
        .overlay(alignment: .topTrailing) {
            if let tag = impactTag(for: card) {
                ImpactTag(text: tag)
                    .offset(x: -16, y: -11)
                    .transition(.appRise)
            }
        }
        .animation(reduceMotion ? nil : .appSmooth, value: impactTag(for: card))
        .zIndex(position.z)
        .accessibilitySortPriority(raised == card.id ? 100 : (raised == nil ? Double(cards.count - index) : 50 - Double(index)))
        .modifier(StackAssembly(trigger: assembly, index: index, reduceMotion: reduceMotion))
        // Behind Today's card, holding the pile tilts it (TouchLean), so cards there
        // have no long-press menu: a raised card's header has Edit, and new cards
        // are added in Settings or from Add.
        .contextMenu {
            if !hasHero, card.id != .all, raised == card.id {
                Button { onEdit(card.id) } label: {
                    Label { Text("Edit card") } icon: { Image.app("pencil") }
                }
            }
        }
        .accessibilityLabel(Text(card.name))
        .accessibilityValue(Text(accessibilityValue(for: card)))
        .accessibilityHint(raised == card.id ? Text("Puts the card back") : Text("Shows its payments"))
        .accessibilityAddTraits(raised == card.id ? .isSelected : [])
        .accessibilityAction(named: Text("Edit card")) {
            if card.id != .all { onEdit(card.id) }
        }
    }

    /// In front at rest, read first by VoiceOver. While a card is raised it steps
    /// back and fades under the tucked cards, and returns with the deck.
    private func heroLayer(_ hero: Hero) -> some View {
        let isAway = raised != nil
        return hero
            // Its own height, never the deck's: the deck's height is built from this
            // measurement, so a hero that filled what it was offered would grow forever.
            .fixedSize(horizontal: false, vertical: true)
            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { measuredHeroHeight = $0 }
            .modifier(CardTilt(depth: 0))
            // Gives a little as a payment lands, then springs back.
            .modifier(StackHit(trigger: heroHits, kind: .give, reduceMotion: reduceMotion))
            // Keep the hero below the selected card and panel in both states.
            // It fades smoothly along the unified progress curve and never crosses the raised deck.
            .opacity(CardStackPhysics.heroOpacity(progress: raiseProgress))
            .scaleEffect(reduceMotion ? 1 : (1 - raiseProgress * 0.03))
            .zIndex(60)
            .allowsHitTesting(!isAway)
            .accessibilityHidden(isAway)
            .accessibilitySortPriority(Double(cards.count) + 1)
            .modifier(StackAssembly(trigger: assembly, index: cards.count, reduceMotion: reduceMotion))
    }

    /// "−£4.50" over the card a payment just came from, while its Undo is offered.
    /// Not on a raised deck, and never with amounts hidden.
    private func impactTag(for card: CardSummary) -> String? {
        guard let impact, !isMasked, raised == nil, card.id == .card(impact.cardID) else { return nil }
        return impact.label
    }

    /// Keep the hero in its resting slot while fading. No z-order flip.
    private var heroTop: CGFloat {
        CGFloat(cards.count) * (peek + spread)
    }

    private func cycleFlow(for card: CardSummary) -> CardCycleFlow? {
        guard case .card(let id) = card.id else { return nil }
        return flows[id] ?? CardCycleFlow()
    }

    private func accessibilityValue(for card: CardSummary) -> String {
        guard !isMasked else { return AppLanguage.localized("Hidden", locale: locale) }
        let amount = card.balance.formatted(locale: locale)
        guard raised == card.id, let flow = cycleFlow(for: card) else { return amount }
        return amount + ", " + flow.caption(currencyCode: card.balance.currencyCode, locale: locale, isSpendable: card.isSpendable, isMasked: false)
    }

    /// The board's positions: stacked by `peek` at rest; raised card on top and the
    /// others tucked under the payments, each a little smaller.
    private func placement(of card: CardSummary, index: Int) -> (top: CGFloat, scale: CGFloat, z: Double) {
        guard let raised = raised else {
            let scale = CardStackLayout.restScale(index: index, count: pileCount, isAggregate: card.id == .all && aggregateHasFace, flat: reduceMotion || dynamicTypeSize.isAccessibilitySize)
            let top = CardStackLayout.restTop(index: index, hasAggregate: aggregateHasFace, height: cardHeight, peek: peek, spread: spread)
            return (top, scale, Double(index))
        }
        if card.id == raised { return (0, 1, 100) }
        let tucked = cards.filter { $0.id != raised && $0.id != .all }
        let behind = card.id == .all ? tucked.count : (tucked.firstIndex { $0.id == card.id } ?? 0)
        return (CGFloat(behind) * peek, reduceMotion || dynamicTypeSize.isAccessibilitySize ? 1 : 0.97, 1 + 49 * Double(behind) / Double(max(1, cards.count)))
    }

    /// Extra gap per card while the page is pulled past its top: a fifth of the pull,
    /// capped so a long pull-to-refresh doesn't scatter the deck. None with Reduce Motion
    /// or while a card is raised.
    private var spread: CGFloat {
        guard !reduceMotion, raised == nil else { return 0 }
        return CardStackLayout.accordion(offset: stretch.offset, interacting: stretch.isInteracting, peek: peek, count: pileCount)
    }

    /// Matches `CardEditorTarget.id`, so the editor zooms out of this card.
    private func editorID(of card: CardSummary) -> String {
        switch card.id {
        case .all: "all"
        case .card(let id): id.uuidString
        }
    }

    private var restHeight: CGFloat {
        if hasHero { return CGFloat(cards.count) * peek + heroHeight }
        return CardStackLayout.restHeight(count: cards.count, hasAggregate: hasAggregate, height: cardHeight, peek: peek)
    }

    private var tuckedTail: CGFloat {
        guard cards.count > 1 else { return 0 }
        return (aggregateHasFace && raised != .all ? cardHeight : compactHeight) + CGFloat(max(0, cards.count - 2)) * peek
    }

    /// Every visual destination follows the binding in the same transaction.
    private func select(_ target: CardFilter?) {
        withAnimation(stackAnimation) { raised = target }
    }

    /// Runs once, on the Today that follows onboarding (`AppRouter.isArrivingFromOnboarding`).
    private func assembleIfArriving() {
        guard router.isArrivingFromOnboarding else { return }
        router.isArrivingFromOnboarding = false
        assembly += 1
    }

    private var raisedName: String? {
        cards.first { $0.id == raised }?.name
    }
}

/// Layout values keep a single live payment panel and let the layout measure its
/// real 0–3 rows at the proposed width, including wrapped AX text, before placing
/// the tucked deck. No guessed height or asynchronous geometry correction.
private struct StackDeckTop: LayoutValueKey {
    static let defaultValue: CGFloat = 0
}

private struct StackDeckTucked: LayoutValueKey {
    static let defaultValue = false
}

private struct StackDeckPanel: LayoutValueKey {
    static let defaultValue = false
}

struct StackDeckLayout: Layout {
    let restHeight: CGFloat
    let cardHeight: CGFloat
    let tailHeight: CGFloat
    let isRaised: Bool

    static func expandedHeight(cardHeight: CGFloat, panelHeight: CGFloat, tailHeight: CGFloat) -> CGFloat {
        cardHeight + 12 + panelHeight + (tailHeight > 0 ? 16 + tailHeight : 0)
    }

    static func tuckedOrigin(cardHeight: CGFloat, panelHeight: CGFloat) -> CGFloat {
        cardHeight + 12 + panelHeight + 16
    }

    private func panelHeight(_ subviews: Subviews, width: CGFloat?) -> CGFloat {
        guard isRaised, let panel = subviews.first(where: { $0[StackDeckPanel.self] }) else { return 0 }
        return panel.sizeThatFits(ProposedViewSize(width: width, height: nil)).height
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? subviews.map { $0.sizeThatFits(.unspecified).width }.max() ?? 0
        let height = isRaised
            ? Self.expandedHeight(cardHeight: cardHeight, panelHeight: panelHeight(subviews, width: width), tailHeight: tailHeight)
            : restHeight
        return CGSize(width: width, height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let panelHeight = panelHeight(subviews, width: bounds.width)
        let tucked = Self.tuckedOrigin(cardHeight: cardHeight, panelHeight: panelHeight)
        for subview in subviews {
            let top = subview[StackDeckPanel.self] ? cardHeight + 12
                : subview[StackDeckTop.self] + (subview[StackDeckTucked.self] ? tucked : 0)
            subview.place(at: CGPoint(x: bounds.minX, y: bounds.minY + top),
                          anchor: .topLeading, proposal: ProposedViewSize(width: bounds.width, height: nil))
        }
    }
}

/// Pure geometry shared by the stack and its regression tests. The aggregate
/// has an uninterrupted full face; account strips remain readable below it.
enum CardStackLayout {
    /// Normal scrolling translates the page without changing its internal geometry.
    /// Only pulling past the top drives the stack's existing fan-out.
    static func overscrollOffset(_ offset: CGFloat) -> CGFloat {
        offset.isFinite ? min(0, offset) : 0
    }

    /// Signed offset; native overscroll drives fan-out, active upward drag compresses.
    /// Cap total displacement for long decks and preserve at least 90% of each strip.
    static func accordion(offset: CGFloat, interacting: Bool, peek: CGFloat, count: Int) -> CGFloat {
        guard offset.isFinite, count > 1 else { return 0 }
        let depth = CGFloat(count - 1)
        if offset < 0 {
            let cap = min(18, 48 / depth)
            return cap * (-offset) / (90 - offset)
        }
        guard interacting else { return 0 }
        let cap = min(5, peek * 0.10, 18 / depth)
        return -cap * offset / (100 + offset)
    }

    /// How much of each strip shows: the full `base` up to four strips, then four
    /// strips' worth shared between them, never less than `floor`.
    static func stripPeek(base: CGFloat, count: Int, tightens: Bool, floor: CGFloat) -> CGFloat {
        guard tightens, count > 4 else { return base }
        return max(floor, base * 4 / CGFloat(count))
    }

    static func compactHeight(height: CGFloat, peek: CGFloat) -> CGFloat {
        min(height, peek + 12)
    }

    static func restScale(index: Int, count: Int, isAggregate: Bool, flat: Bool) -> CGFloat {
        guard !flat, !isAggregate else { return 1 }
        let depth = max(1, count - index)
        return 1 - min(CGFloat(depth) * 0.012, 0.036)
    }

    static func restTop(index: Int, hasAggregate: Bool, height: CGFloat, peek: CGFloat, spread: CGFloat) -> CGFloat {
        guard index > 0 else { return 0 }
        if hasAggregate {
            return height + 8 + CGFloat(index - 1) * peek + CGFloat(index - 1) * spread + max(0, spread)
        }
        return CGFloat(index) * (peek + spread)
    }

    static func restHeight(count: Int, hasAggregate: Bool, height: CGFloat, peek: CGFloat) -> CGFloat {
        guard count > 0 else { return 0 }
        if hasAggregate && count == 1 { return height }
        return restTop(index: count - 1, hasAggregate: hasAggregate, height: height, peek: peek, spread: 0)
            + compactHeight(height: height, peek: peek)
    }
}

/// The arrival choreography for one card: jump below its place (MoveKeyframe, so
/// there's no frame-ordering trick), wait its turn, then spring up. Top card first,
/// 60 ms apart. With Reduce Motion it only fades in.
struct StackAssembly: ViewModifier {
    let trigger: Int
    let index: Int
    let reduceMotion: Bool

    struct Values: Equatable {
        var y: CGFloat = 0
        var opacity: Double = 1
    }

    func body(content: Content) -> some View {
        content.keyframeAnimator(initialValue: Values(), trigger: trigger) { view, value in
            view
                .offset(y: value.y)
                .opacity(value.opacity)
        } keyframes: { _ in
            Self.keyframes(index: index, reduceMotion: reduceMotion)
        }
    }

    /// Each card's turn. Never 0, not even the first card's: a keyframe that takes no
    /// time gives an offset that isn't a number, and the card loses its whole layout.
    static func wait(index: Int) -> TimeInterval {
        // 60, 50, 40, 35 ms between cards, then 30: the deck gathers pace as it fills,
        // rather than ticking in even steps.
        let gaps: [TimeInterval] = [0.06, 0.05, 0.04, 0.035]
        let total = (0..<max(0, index)).reduce(0.0) { sum, step in sum + (step < gaps.count ? gaps[step] : 0.03) }
        return max(1.0 / 120, total)
    }

    @KeyframesBuilder<Values>
    static func keyframes(index: Int, reduceMotion: Bool) -> some Keyframes<Values> {
        let rise: CGFloat = reduceMotion ? 0 : 120 + CGFloat(index) * 24
        KeyframeTrack(\.y) {
            MoveKeyframe(rise)
            LinearKeyframe(rise, duration: wait(index: index))
            SpringKeyframe(0, duration: 0.45, spring: Spring(duration: 0.45, bounce: 0.12))
        }
        KeyframeTrack(\.opacity) {
            MoveKeyframe(0)
            LinearKeyframe(0, duration: wait(index: index))
            LinearKeyframe(1, duration: 0.2)
        }
    }
}

/// One continuous card surface. The visible strip stays readable in the pile;
/// the front or selected card has room for a display balance.
struct StackCardFace: View {
    let card: CardSummary
    let height: CGFloat
    let peek: CGFloat
    let isExpanded: Bool
    let showsFullFace: Bool
    var flow: CardCycleFlow? = nil
    var isMasked = false
    /// The original layout's aggregate never folds to a strip, so it skips the mask.
    /// Behind Today's card it is a strip like the others and needs it.
    var aggregateKeepsFace = true
    /// How much narrower the stack draws this card about its centre (deeper cards
    /// are a little narrower). Only the card's shape narrows; its words keep their
    /// size and sit `Metrics.cardContentInset` from the edges of the card in front.
    var widthScale: CGFloat = 1
    var allowsLiveShadow = true
    /// The amount's own width, measured: a strip's amount ends on the shared edge.
    @State private var amountWidth: CGFloat = 0
    @Environment(\.locale) private var locale
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.colorScheme) private var scheme
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ViewBuilder private var amount: some View {
        if isMasked {
            BalanceMask(diameter: 12)
        } else {
            BalanceTypography.text(card.balance, locale: locale, primary: card.tint.foreground,
                                      secondary: card.tint.secondaryForeground, increasedContrast: contrast == .increased)
        }
    }
    private var isAggregate: Bool { card.id == .all }

    private var visibleHeight: CGFloat {
        showsFullFace ? height : CardStackLayout.compactHeight(height: height, peek: peek)
    }

    private var surfaceScale: CGFloat { visibleHeight / max(1, height) }

    /// The card drawn at full height and squeezed to the strip by `surfaceScale`.
    /// Its corners are pre-stretched by the same factor, so after the squeeze they
    /// are the app's standard card corners (`Metrics.cardRadius`, continuous, as in
    /// `CardSurfaceStyle`), not flattened ovals.
    private var foldedShape: RoundedRectangle {
        StackCardFace.foldedShape(scale: surfaceScale, widthScale: widthScale)
    }

    /// The card's shape, drawn at full size and squeezed to `scale` of its height and
    /// `widthScale` of its width. Its corners are pre-stretched by both, so after the
    /// squeeze they are the standard card corners (`Metrics.cardRadius`, continuous).
    static func foldedShape(scale: CGFloat, widthScale: CGFloat = 1) -> RoundedRectangle {
        RoundedRectangle(
            cornerSize: CGSize(width: Metrics.cardRadius / max(widthScale, 0.01),
                               height: Metrics.cardRadius / max(scale, 0.01)),
            style: .continuous
        )
    }

    private var edge: Color {
        // Bone already has its own tested hairline. Never stack another stroke on it.
        card.tint == .bone ? card.tint.border : card.tint.foreground.opacity(contrast == .increased ? 0.18 : 0.09)
    }

    var body: some View {
        GeometryReader { geometry in
            // Every card's words sit `Metrics.cardContentInset` in from the edges of the
            // card in front, whatever this card's width scale: names line up with
            // "Today", amounts end where Today's days-to-payday pill ends.
            let inset = Metrics.cardContentInset
            let width = max(1, geometry.size.width - inset * 2)
            // The narrowed card's sides, for the strokes drawn at their real size.
            let narrowing = geometry.size.width * (1 - widthScale) / 2
            let vertical = dynamicTypeSize.isAccessibilitySize
            let compactScale: CGFloat = vertical ? 0.60 : 0.48
            let nameHeight = vertical ? peek * 0.55 : peek
            let footerHeight = vertical ? height * 0.48 : (flow == nil ? 42 : 62)
            let balanceHeight = max(1, height - nameHeight - footerHeight - 16)
            ZStack(alignment: .topLeading) {
                foldedShape
                    .fill(card.tint.surfaceGradient(increasedContrast: contrast == .increased))
                    .overlay {
                        // The tint's own sheen, sliding with the phone's tilt.
                        MovingSheen(shoulder: contrast == .increased ? .clear : card.tint.surfaceSheenColor(dark: scheme == .dark),
                                    cornerSize: foldedShape.cornerSize)
                    }
                    .scaleEffect(x: widthScale, y: surfaceScale, anchor: .top)
                    .modifier(CardElevation(compact: !isExpanded))
                    .modifier(TiltShadow(isEnabled: allowsLiveShadow))

                ZStack(alignment: .topLeading) {
                    name
                        .frame(width: vertical ? width : width * 0.46, alignment: .leading)
                        .frame(height: showsFullFace ? nameHeight : (vertical ? peek * 0.46 : peek), alignment: .leading)
                        .offset(x: inset)

                    // The font, text layout width and anchor never change on selection.
                    // Only the scale and translation change; there is one rolling Text.
                    amount
                        .font(.screenValue)
                        .tracking(-0.5)
                        .lineLimit(1)
                        .minimumScaleFactor(0.6)
                        .layoutPriority(1)
                        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { measured in
                            guard abs(measured - amountWidth) > 0.5 else { return }
                            // The first measure places it; later ones (a balance rolling to
                            // more or fewer digits) slide it along with the roll.
                            if amountWidth == 0 || reduceMotion {
                                amountWidth = measured
                            } else {
                                withAnimation(.appSmooth) { amountWidth = measured }
                            }
                        }
                        .contentTransition(isMasked || reduceMotion || isAggregate ? .identity : .numericText(value: Double(card.balance.minorUnits)))
                        .animation(reduceMotion ? nil : .appSmooth, value: isMasked)
                        .animation(reduceMotion ? nil : .appSmooth, value: card.balance.minorUnits)
                        .frame(width: width, height: showsFullFace ? balanceHeight : peek, alignment: .leading)
                        .scaleEffect(showsFullFace ? 1 : compactScale, anchor: .leading)
                        // A strip's amount is placed by its measured width; not drawn for the
                        // one layout pass before that, so it never flashes at the far edge.
                        .opacity(amountWidth == 0 && !showsFullFace && !vertical ? 0 : 1)
                        .offset(
                            // In a strip the amount ends on the trailing edge (anchor and
                            // alignment stay leading, so raising a card only scales and
                            // moves it); stacked at large text sizes it sits under the name.
                            x: showsFullFace || vertical ? inset : inset + width - amountWidth * compactScale,
                            y: showsFullFace ? nameHeight : (vertical ? peek * 0.24 : 0)
                        )

                    HStack(alignment: .bottom, spacing: 8) {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(caption)
                                .font(.rowDetail)
                                .foregroundStyle(card.tint.secondaryForeground(increasedContrast: contrast == .increased))
                                .lineLimit(2)
                                .minimumScaleFactor(0.8)
                            if let flow {
                                Text(flow.caption(currencyCode: card.balance.currencyCode, locale: locale, isSpendable: card.isSpendable, isMasked: isMasked))
                                    .font(.caption)
                                    .foregroundStyle(card.tint.secondaryForeground(increasedContrast: contrast == .increased))
                                    .lineLimit(vertical ? 4 : 2)
                                    .minimumScaleFactor(0.65)
                                    .contentTransition(.opacity)
                                    .opacity(isExpanded ? 1 : 0)
                                    .accessibilityHidden(!isExpanded)
                            }
                        }
                        Spacer(minLength: 0)
                        Image.app(isAggregate ? "square.stack" : "creditcard")
                            .font(.title3)
                            .foregroundStyle(card.tint.secondaryForeground(increasedContrast: contrast == .increased))
                            .accessibilityHidden(true)
                    }
                    .frame(width: width)
                    .frame(height: footerHeight, alignment: .bottomLeading)
                    .offset(y: height - footerHeight - 16)
                    .offset(x: inset)
                    .opacity(showsFullFace ? 1 : 0)
                    .allowsHitTesting(false)
                    .accessibilityHidden(!showsFullFace)
                }
                .frame(width: geometry.size.width, height: height, alignment: .topLeading)
                .offset(x: -narrowing)
                .frame(width: max(1, geometry.size.width * widthScale), height: visibleHeight, alignment: .topLeading)
                .clipShape(RoundedRectangle(cornerRadius: Metrics.cardRadius, style: .continuous))
                .offset(x: narrowing)

                // The edges are drawn at the strip's real height, not squeezed: a
                // squeezed stroke thins its top edge (the bevel's highlight) to a third.
                if contrast != .increased {
                    // A restrained white highlight is separate from the tint's contrast edge.
                    RoundedRectangle(cornerRadius: Metrics.cardRadius, style: .continuous)
                        .strokeBorder(CardSurfaceStyle.highlight, lineWidth: 1)
                        .frame(height: visibleHeight)
                        .padding(.horizontal, narrowing)
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                }

                RoundedRectangle(cornerRadius: Metrics.cardRadius, style: .continuous)
                    .strokeBorder(edge, lineWidth: card.tint == .bone ? 1 : 0.5)
                    .frame(height: visibleHeight)
                    .padding(.horizontal, narrowing)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            }
            .frame(width: geometry.size.width, height: height, alignment: .topLeading)
        }
        .frame(height: height)
        // The fixed drawing canvas and visible clip share the selection transaction.
        .frame(height: visibleHeight, alignment: .top)
        .foregroundStyle(card.tint.foreground)
        .contentShape(.rect(cornerRadius: Metrics.cardRadius))
    }

    private var name: some View {
        HStack(spacing: 6) {
            if isAggregate {
                Image.app("square.stack")
                    .font(.rowDetail)
                    .accessibilityHidden(true)
            }
            // Cut short rather than shrunk, so every strip's name is the same size.
            Text(card.name)
                .font(.rowTitle)
                .lineLimit(1)
                .truncationMode(.tail)
        }
        .foregroundStyle(card.tint.foreground)
    }

    private var caption: String {
        if let caption = card.caption { return caption }
        if let lastFour = card.lastFour { return "•• \(lastFour)" }
        return AppLanguage.localized("Money you have", locale: locale)
    }
}

/// Under a raised card: its three latest payments.
private struct RaisedCardPayments: View {
    @Environment(\.locale) private var locale
    let filter: CardFilter
    var isMasked = false
    @Environment(MoneyStore.self) private var store

    var body: some View {
        let payments = store.recentPayments(for: filter)
        VStack(alignment: .leading, spacing: 0) {
            Text("Recent payments")
                .font(.sectionTitle)
                .accessibilityAddTraits(.isHeader)
                .padding(.bottom, Metrics.rowTextSpacing)
            if payments.isEmpty {
                Text("No payments on this card yet.")
                    .font(.rowDetail)
                    .foregroundStyle(Palette.iron)
                    .frame(maxWidth: .infinity, minHeight: 58)
            } else {
                ForEach(payments) { payment in
                    PaymentRow(payment: payment, isMasked: isMasked, hidesDuplicateSubtitle: true)
                        .padding(.vertical, Metrics.groupedRowVertical)
                    if payment.id != payments.last?.id {
                        Divider().padding(.leading, Metrics.textLeadingInset)
                    }
                }
            }
        }
        .padding(.horizontal, Metrics.groupedHorizontal)
        .padding(.vertical, Metrics.groupedVertical)
        .background(Palette.paper, in: .rect(cornerRadius: Metrics.cardRadius))
    }
}

extension CardCycleFlow {
    func caption(currencyCode: String, locale: Locale, isSpendable: Bool, isMasked: Bool) -> String {
        if isMasked { return AppLanguage.localized("This cycle · ••••••", locale: locale) }
        if income == 0 && expenses == 0 { return AppLanguage.localized("No activity this cycle", locale: locale) }
        let outgoing = Money(minorUnits: expenses, currencyCode: currencyCode).formatted(locale: locale, showsFraction: false)
        if !isSpendable && income == 0 {
            return AppLanguage.localized("This cycle · −\(outgoing) out", locale: locale)
        }
        let incoming = Money(minorUnits: income, currencyCode: currencyCode).formatted(locale: locale, showsFraction: false)
        return AppLanguage.localized("This cycle · +\(incoming) in · −\(outgoing) out", locale: locale)
    }
}

extension TodayCardStack where Hero == EmptyView {
    /// The original stack, without a front card.
    init(
        cards: [CardSummary],
        flows: [UUID: CardCycleFlow] = [:],
        isMasked: Bool = false,
        stretch: StackStretch,
        zoom: Namespace.ID,
        raised: Binding<CardFilter?>,
        onNewCard: @escaping @MainActor () -> Void,
        onEdit: @escaping @MainActor (CardFilter) -> Void
    ) {
        self.init(cards: cards, flows: flows, isMasked: isMasked, stretch: stretch, zoom: zoom,
                  raised: raised, onNewCard: onNewCard, onEdit: onEdit, impact: nil, heroView: nil)
    }
}

/// A payment that just landed on Today: which card paid, and the amount as shown.
struct StackImpact: Equatable {
    let id: UUID
    let cardID: Card.ID
    let label: String
}

/// The hit a payment makes: the card paid from dips 3 pt, Today's card gives to 97.5%,
/// then each springs back. Springs on a stored value (`appPress` in, `appCard` back),
/// so a quick run of payments picks up from wherever the card is instead of
/// restarting. Nothing moves with Reduce Motion; the numbers still change, and the
/// Undo accessory says what happened.
struct StackHit: ViewModifier {
    enum Kind { case dip, give }
    let trigger: Int
    let kind: Kind
    let reduceMotion: Bool
    @State private var amount = 0.0

    func body(content: Content) -> some View {
        content
            .offset(y: kind == .dip ? amount * 3 : 0)
            .scaleEffect(kind == .give ? 1 - amount * 0.025 : 1)
            .onChange(of: trigger) {
                guard !reduceMotion else { return }
                withAnimation(.appPress) {
                    amount = 1
                } completion: {
                    withAnimation(.appCard) { amount = 0 }
                }
            }
    }
}

/// Pure continuous physics curves and gesture arbitration shared by `TodayCardStack`
/// and its deterministic unit tests.
enum CardStackPhysics {
    enum GestureAxis: Equatable {
        case horizontal
        case vertical
    }

    static func gestureAxis(dx: CGFloat, dy: CGFloat) -> GestureAxis? {
        if abs(dx) > 12 && abs(dx) > abs(dy) * 1.35 {
            return .horizontal
        }
        if dy > 12 && dy > abs(dx) * 1.25 {
            return .vertical
        }
        return nil
    }

    static func dismissProgress(dragY: CGFloat, travel: CGFloat = 220) -> CGFloat {
        guard dragY.isFinite, travel > 0 else { return 1 }
        return min(1, max(0, 1 - max(0, dragY) / travel))
    }

    static func shouldDismiss(dragY: CGFloat, predictedEndY: CGFloat) -> Bool {
        predictedEndY > 90 || dismissProgress(dragY: dragY) < 0.62
    }

    static func panelReveal(progress: CGFloat) -> CGFloat {
        min(1, max(0, (progress - 0.25) / 0.75))
    }

    static func heroOpacity(progress: CGFloat) -> Double {
        max(0, 1 - Double(progress) * 1.4)
    }

    static func isBackFace(angle: Double) -> Bool {
        let normalized = angle.truncatingRemainder(dividingBy: 360)
        let positive = normalized < 0 ? normalized + 360 : normalized
        return positive > 90 && positive < 270
    }

    static func snappedFlipAngle(current: Double, predictedEndWidth: CGFloat, baseAngle: Double) -> Double {
        if predictedEndWidth > 120 {
            return baseAngle + 180
        }
        if predictedEndWidth < -120 {
            return baseAngle - 180
        }
        return (current / 180).rounded() * 180
    }
}

/// The raised card's optional back face (reached by horizontal drag-to-spin or the flip button).
private struct StackCardBackFace: View {
    let card: CardSummary
    let height: CGFloat
    let flow: CardCycleFlow?
    var isMasked = false
    @Environment(\.locale) private var locale
    @Environment(\.colorSchemeContrast) private var contrast

    private var edge: Color {
        card.tint == .bone ? card.tint.border : card.tint.foreground.opacity(contrast == .increased ? 0.18 : 0.09)
    }

    private var secondary: Color {
        card.tint.secondaryForeground(increasedContrast: contrast == .increased)
    }

    var body: some View {
        ZStack(alignment: .topLeading) {
            RoundedRectangle(cornerRadius: Metrics.cardRadius, style: .continuous)
                .fill(card.tint.surfaceGradient(increasedContrast: contrast == .increased))
                .modifier(CardElevation(compact: false))

            VStack(alignment: .leading, spacing: 10) {
                HStack(alignment: .firstTextBaseline) {
                    Text(card.name)
                        .font(.rowTitle)
                        .foregroundStyle(card.tint.foreground)
                        .lineLimit(1)
                    Spacer(minLength: 8)
                    Text(card.balance.currencyCode)
                        .font(.caption)
                        .foregroundStyle(secondary)
                }

                if let lastFour = card.lastFour {
                    Text("•••• •••• •••• \(lastFour)")
                        .font(.rowValue)
                        .monospacedDigit()
                        .foregroundStyle(card.tint.foreground)
                        .lineLimit(1)
                }

                Spacer(minLength: 4)

                VStack(alignment: .leading, spacing: 4) {
                    Text(card.isSpendable ? "Counts toward Today" : "Tracked separately")
                        .font(.rowDetail)
                        .foregroundStyle(secondary)
                    if let flow {
                        Text(flow.caption(currencyCode: card.balance.currencyCode, locale: locale, isSpendable: card.isSpendable, isMasked: isMasked))
                            .font(.caption)
                            .foregroundStyle(secondary)
                            .lineLimit(2)
                    }
                }
            }
            .padding(Metrics.cardContentInset)

            RoundedRectangle(cornerRadius: Metrics.cardRadius, style: .continuous)
                .strokeBorder(edge, lineWidth: card.tint == .bone ? 1 : 0.5)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        }
        .frame(height: height)
        .contentShape(.rect(cornerRadius: Metrics.cardRadius))
    }
}

/// The amount that just left a card, sitting on its top edge.
struct ImpactTag: View {
    let text: String

    var body: some View {
        Text(text)
            .font(.caption)
            // Ink, not red: spending isn't an error. Red stays for "over".
            .foregroundStyle(Palette.ink)
            .lineLimit(1)
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .background(Palette.paper, in: .capsule)
            .shadow(color: Palette.obsidian.opacity(0.14), radius: 6, y: 2)
            .accessibilityHidden(true)
    }
}
