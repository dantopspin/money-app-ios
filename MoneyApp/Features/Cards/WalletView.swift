import SwiftUI

/// Every card in a Wallet-style stack. Tap one and it rises to the top: the
/// cards above tuck in behind it, the cards below drop off the screen, and its
/// payments slide up underneath. Tap Close, or the card again, to put it back.
///
/// The motion is done with `visualEffect`, so the stack never re-lays out:
/// each card only moves by its own offset, read from its frame in the scroll view.
/// Adapted from Balaji Venkatesh's Apple Wallet card animation.
struct WalletView: View {
    @Environment(MoneyStore.self) private var store
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var selection: Card.ID?
    @State private var containerHeight: Double = 0
    /// Where a raised card lands: just below the navigation bar.
    @State private var topInset: Double = 0
    @State private var editingCard: CardEditorTarget?

    init(selection: Card.ID? = nil) {
        _selection = State(initialValue: selection)
    }

    /// Each card shows this much of itself in the stack.
    private let cardHeight = 200.0
    private let peek = 64.0

    var body: some View {
        let cards = walletCards

        ScrollView {
            VStack(spacing: peek - cardHeight) {
                ForEach(cards) { card in
                    cardButton(card, in: cards)
                }
            }
            // Room for the last card to show in full.
            .padding(.bottom, cardHeight - peek)
        }
        .scrollIndicators(.hidden)
        .scrollDisabled(selection != nil)
        .safeAreaPadding(.horizontal)
        .safeAreaPadding(.top, 8)
        .onGeometryChange(for: Double.self) { $0.size.height } action: { containerHeight = $0 }
        .onScrollGeometryChange(for: Double.self) { $0.contentInsets.top } action: { _, inset in topInset = inset }
        .overlay(alignment: .top) {
            if let card = selectedCard {
                WalletCardPayments(card: card)
                    .padding(.top, cardHeight + Metrics.rowSpacing + 8)
                    .transition(reduceMotion ? .opacity : .move(edge: .bottom).combined(with: .opacity))
            }
        }
        .background(Palette.paper)
        .navigationTitle(selection == nil ? "Cards" : "")
        .navigationBarTitleDisplayMode(.inline)
        .navigationBarBackButtonHidden(selection != nil)
        .toolbar { toolbar }
        .haptic(.selection, trigger: selection)
        .sheet(item: $editingCard) { target in
            CardEditorSheet(card: target.card, defaultCurrency: store.currencyCode)
        }
    }

    // MARK: Cards

    private func cardButton(_ card: Card, in cards: [Card]) -> some View {
        let isSelected = card.id == selection
        let index = cards.firstIndex { $0.id == card.id } ?? 0
        let selectedIndex = cards.firstIndex { $0.id == selection } ?? 0
        let isAnySelected = selection != nil
        let isBelow = isAnySelected && index > selectedIndex
        let height = containerHeight
        let top = topInset
        let reduceMotion = reduceMotion

        return Button {
            withAnimation(.appCard) {
                selection = isSelected ? nil : card.id
            }
        } label: {
            CardTile(card: summary(for: card))
                .frame(height: cardHeight, alignment: .top)
        }
        .buttonStyle(.pressable)
        .visualEffect { content, proxy in
            let minY = proxy.frame(in: .scrollView).minY
            // Selected and above: rise to the top. Below: drop past the bottom edge.
            let offset = isBelow ? height - minY : top - minY
            let scale = isAnySelected && !isSelected && !isBelow ? 0.94 : 1
            return content
                .scaleEffect(reduceMotion ? 1 : scale, anchor: .top)
                .offset(y: isAnySelected && !reduceMotion ? offset : 0)
                .opacity(isAnySelected && !isSelected && reduceMotion ? 0 : 1)
        }
        .allowsHitTesting(!isAnySelected || isSelected)
        .accessibilityHidden(isAnySelected && !isSelected)
        .accessibilityHint(isSelected ? Text("Puts the card back.") : Text("Shows its payments."))
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    // MARK: Toolbar

    @ToolbarContentBuilder
    private var toolbar: some ToolbarContent {
        if let card = selectedCard {
            ToolbarItem(placement: .cancellationAction) {
                Button("Close", systemImage: "xmark") {
                    withAnimation(.appCard) { selection = nil }
                }
            }
            ToolbarItem(placement: .primaryAction) {
                Button("Edit card", systemImage: "pencil") { editingCard = .edit(card) }
            }
        } else {
            ToolbarItem(placement: .primaryAction) {
                Button("Add a card", systemImage: "plus") { editingCard = .new }
            }
        }
    }

    // MARK: Data

    private var walletCards: [Card] {
        store.cards
    }

    private var selectedCard: Card? {
        store.cards.first { $0.id == selection }
    }

    private func summary(for card: Card) -> CardSummary {
        store.cardSummaries.first { $0.id == .card(card.id) }
            ?? CardSummary(id: .card(card.id), name: card.name, balance: store.balance(of: card), tint: card.tint, lastFour: nil)
    }
}

#Preview {
    NavigationStack {
        WalletView()
    }
    .environment(MoneyStore.sample())
}
