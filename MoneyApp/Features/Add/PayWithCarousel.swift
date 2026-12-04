import SwiftUI

/// Pay with: swipe between cards, or tap one. The card in the middle is the one
/// the payment goes on. Page dots show where you are in the deck.
struct PayWithCarousel<Face: View>: View {
    let cards: [Card]
    @Binding var selection: Card.ID?
    @ViewBuilder let face: (Card, Bool) -> Face

    /// How much of the neighbouring cards peeks in at each side.
    private let peek: CGFloat = 30
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(spacing: 12) {
            ScrollView(.horizontal) {
                LazyHStack(spacing: 10) {
                    ForEach(cards) { card in
                        Button {
                            selection = card.id
                        } label: {
                            face(card, card.id == selection)
                        }
                        .buttonStyle(.carouselCardPressable)
                        .accessibilityAddTraits(card.id == selection ? .isSelected : [])
                        .containerRelativeFrame(.horizontal) { width, _ in max(0, width - peek * 2) }
                        .id(card.id)
                    }
                }
                .scrollTargetLayout()
            }
            .scrollTargetBehavior(.viewAligned)
            .scrollPosition(id: $selection, anchor: .center)
            .contentMargins(.horizontal, peek, for: .scrollContent)
            .scrollIndicators(.hidden)
            .scrollClipDisabled()
            .animation(reduceMotion ? nil : .appSmooth, value: selection)
            .haptic(.selection, trigger: selection)

            if cards.count > 1 {
                dots
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(Text("Pay with"))
    }

    private var dots: some View {
        HStack(spacing: 6) {
            ForEach(cards) { card in
                Capsule()
                    .fill(card.id == selection ? Palette.ink : Palette.ash)
                    .frame(width: card.id == selection ? 18 : 6, height: 6)
            }
        }
        .animation(reduceMotion ? nil : .appSmooth, value: selection)
        .accessibilityHidden(true)
    }
}
