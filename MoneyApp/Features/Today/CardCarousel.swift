import SwiftUI

/// Swipeable card stack, "All cards" first. Snaps card by card with native paging
/// physics; side cards shrink and fade as they scroll away.
struct CardCarousel: View {
    let cards: [CardSummary]
    @Binding var selection: CardFilter?
    let onNewCard: @MainActor () -> Void
    let onEdit: @MainActor (CardFilter) -> Void
    /// Tap a card: open the Wallet stack with it raised.
    let onOpen: @MainActor (CardFilter) -> Void
    /// Shared with Today's navigation destination for the zoom into the Wallet.
    let zoomNamespace: Namespace.ID
    @AccessibilityFocusState private var focusedCard: CardFilter?

    var body: some View {
        ScrollView(.horizontal) {
            LazyHStack(spacing: Metrics.rowSpacing) {
                ForEach(cards) { card in
                    Button { onOpen(card.id) } label: {
                        CardTile(card: card)
                    }
                    .buttonStyle(.pressable)
                    // The card itself grows into the Wallet (App Store-style zoom, system transition).
                    .matchedTransitionSource(id: card.id, in: zoomNamespace) { source in
                        source.clipShape(.rect(cornerRadius: Metrics.cardRadius))
                    }
                    .containerRelativeFrame(.horizontal, count: 10, span: 8, spacing: Metrics.rowSpacing)
                    .contextMenu {
                        if card.id != .all {
                            Button("Edit card", systemImage: "pencil") { onEdit(card.id) }
                        }
                        Button("Show all cards", systemImage: "rectangle.stack") { onOpen(.all) }
                        Button("New card", systemImage: "plus", action: onNewCard)
                    }
                    // VoiceOver: swipe up or down on a card to move to the next one.
                    .accessibilityElement(children: .combine)
                    .accessibilityHint(cards.count > 1 ? Text("Opens your cards. Swipe up or down to switch.") : Text("Opens your cards."))
                    .accessibilityAdjustableAction(adjust)
                    .accessibilityFocused($focusedCard, equals: card.id)
                    .scrollTransition(.interactive, axis: .horizontal) { content, phase in
                        content
                            .scaleEffect(phase.isIdentity ? 1 : 0.92)
                            .opacity(phase.isIdentity ? 1 : 0.6)
                    }
                }
                NewCardTile(action: onNewCard)
                    .containerRelativeFrame(.horizontal, count: 10, span: 4, spacing: Metrics.rowSpacing)
            }
            .scrollTargetLayout()
        }
        .scrollTargetBehavior(.viewAligned)
        .scrollPosition(id: $selection)
        .scrollIndicators(.hidden)
        .safeAreaPadding(.horizontal)
        .haptic(.selection, trigger: selection)
    }

    private func adjust(_ direction: AccessibilityAdjustmentDirection) {
        let ids = cards.map(\.id)
        guard let current = ids.firstIndex(of: selection ?? .all) else { return }
        let next: Int
        switch direction {
        case .increment: next = min(current + 1, ids.count - 1)
        case .decrement: next = max(current - 1, 0)
        @unknown default: return
        }
        guard next != current else { return }
        withAnimation(.appSnappy) { selection = ids[next] }
        focusedCard = ids[next]
    }
}
