import SwiftUI

/// Swipeable card stack, "All cards" first. Snaps card by card with native paging
/// physics; side cards shrink and fade as they scroll away.
struct CardCarousel: View {
    let cards: [CardSummary]
    @Binding var selection: CardFilter?
    let onNewCard: @MainActor () -> Void
    let onEdit: @MainActor (CardFilter) -> Void

    var body: some View {
        ScrollView(.horizontal) {
            LazyHStack(spacing: Metrics.rowSpacing) {
                ForEach(cards) { card in
                    CardTile(card: card)
                        .containerRelativeFrame(.horizontal, count: 10, span: 8, spacing: Metrics.rowSpacing)
                        .contextMenu {
                            if card.id != .all {
                                Button("Edit card", systemImage: "pencil") { onEdit(card.id) }
                            }
                            Button("New card", systemImage: "plus", action: onNewCard)
                        }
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
}
