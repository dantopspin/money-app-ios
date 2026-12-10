import SwiftUI

/// Today's "Log again": the payments you make most often, each one tap from saved.
///
/// The header names the card the pills save to. With one card you live on it is
/// plain text; with more it is a small menu (the card's colour, its name, a chevron)
/// listing those cards with their balances, and the choice is remembered.
///
/// A tap logs at once: the pill's press is the one haptic, and Undo ("Logged Coffee
/// £4.50") stays above the tab bar for 4 s. The row scrolls sideways; a drag that
/// starts on a pill scrolls and doesn't log, because pills are Buttons. Long-press a
/// pill to log it to another card just this once, or to change the amount first.
struct QuickLogSection: View {
    var isMasked = false
    /// Opens the Add sheet filled in with this payment, as a new one.
    let onEditAmount: @MainActor (Payment) -> Void
    @Environment(MoneyStore.self) private var store
    @Environment(\.locale) private var locale
    @AppStorage("today.quickLogCardID") private var storedCardID = ""
    /// The pills' order when Today appeared. Logging one makes it more frequent and
    /// could move it ahead of the one beside it, so a quick second tap would land on
    /// a different payment; the order is held until Today next appears.
    @State private var pinned: [String] = []
    @State private var favoriteEditor: FavoritePayment?
    @State private var favoriteFailed = false
    /// The category badge grows with the pill's words.
    @ScaledMetric(relativeTo: .body) private var badgeSize: CGFloat = 32
    /// A long note is cut short at this width so a pill never outgrows the screen;
    /// the amount beside it is never cut.
    @ScaledMetric(relativeTo: .body) private var titleMaxWidth: CGFloat = 150

    var body: some View {
        if let target = resolvedTarget {
            let favorites = store.favoriteQuickLogItems(for: target)
            let favoriteIDs = Set(favorites.map(\.id))
            let automatic = QuickLogSection.ordered(store.quickLogItems(currencyCode: target.currencyCode), by: pinned)
            let items = favorites + automatic.filter { !favoriteIDs.contains($0.id) }
            if !items.isEmpty {
                VStack(alignment: .leading, spacing: Metrics.rowSpacing) {
                    header(target: target)
                    ScrollView(.horizontal) {
                        HStack(spacing: 8) {
                            ForEach(items) { item in
                                pill(item, target: target)
                            }
                        }
                    }
                    .scrollIndicators(.hidden)
                    // Pills slide out to the screen's edge instead of stopping at the margin.
                    .scrollClipDisabled()
                }
                .onAppear { reconcileStoredCard(); pin() }
                .onChange(of: storedCardID) { pin() }
                .onChange(of: store.cards) { reconcileStoredCard(); pin() }
                .sheet(item: $favoriteEditor) { favorite in
                    FavoritePaymentEditor(favorite: favorite)
                }
                .alert("Couldn't save favorite", isPresented: $favoriteFailed) { Button("OK", role: .cancel) {} }
            }
        }
    }

    /// Cards offered in the quick-log dropdown: all spendable cards when 2+ exist,
    /// otherwise all cards so users with 1 spendable + tracked card(s) can still switch.
    static func selectableCards(in store: MoneyStore) -> [Card] {
        let spendable = store.quickLogCards
        return spendable.count > 1 ? spendable : store.cards
    }

    /// Resilient target selection: honors a valid stored ID, otherwise falls back
    /// cleanly to `quickLogTarget`, `defaultCard`, or the first available card.
    static func resolvedTarget(storedID: String, in store: MoneyStore) -> Card? {
        let candidates = selectableCards(in: store)
        if let id = UUID(uuidString: storedID), let chosen = candidates.first(where: { $0.id == id }) {
            return chosen
        }
        return store.quickLogTarget(storedID: storedID) ?? store.defaultCard ?? store.cards.first
    }

    private var selectableCards: [Card] {
        Self.selectableCards(in: store)
    }

    private var resolvedTarget: Card? {
        Self.resolvedTarget(storedID: storedCardID, in: store)
    }

    private func reconcileStoredCard() {
        guard !storedCardID.isEmpty else { return }
        if let id = UUID(uuidString: storedCardID), store.cards.contains(where: { $0.id == id }) {
            return
        }
        storedCardID = resolvedTarget?.id.uuidString ?? ""
    }

    private func pin() {
        guard let target = resolvedTarget else { pinned = []; return }
        pinned = store.quickLogItems(currencyCode: target.currencyCode).map(\.id)
    }

    /// `items` in the pinned order; anything new goes after, in ranking order.
    static func ordered(_ items: [QuickLogItem], by pinned: [String]) -> [QuickLogItem] {
        guard !pinned.isEmpty else { return items }
        return items.enumerated()
            .sorted { a, b in
                let first = pinned.firstIndex(of: a.element.id) ?? pinned.count + a.offset
                let second = pinned.firstIndex(of: b.element.id) ?? pinned.count + b.offset
                return first < second
            }
            .map(\.element)
    }

    // MARK: Header

    /// Title and card on one line when they fit; the card goes under the title on a
    /// narrow screen, in a longer language or at large text sizes.
    private func header(target: Card) -> some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 8) {
                title
                Spacer(minLength: 8)
                cardControl(target: target)
            }
            VStack(alignment: .leading, spacing: 4) {
                title
                cardControl(target: target)
            }
        }
    }

    private var title: some View {
        Text("Log again")
            .font(.sectionTitle)
            .accessibilityAddTraits(.isHeader)
    }

    @ViewBuilder
    private func cardControl(target: Card) -> some View {
        let cards = selectableCards
        if store.cards.count < 2 || cards.count < 2 {
            Text(target.name)
                .font(.rowDetail)
                .foregroundStyle(Palette.iron)
                .lineLimit(1)
                .accessibilityLabel(Text("Saved to \(target.name)"))
        } else {
            Menu {
                ForEach(cards) { card in
                    Button {
                        storedCardID = card.id.uuidString
                    } label: {
                        Label {
                            Text("\(card.name) · \(card.currencyCode)")
                            Text(balance(of: card))
                        } icon: {
                            if card.id == target.id {
                                Image.app("checkmark")
                            }
                        }
                    }
                }
            } label: {
                HStack(spacing: 6) {
                    Circle()
                        .fill(target.tint.background)
                        .frame(width: 10, height: 10)
                        .overlay { Circle().strokeBorder(target.tint.border, lineWidth: 0.5) }
                        .accessibilityHidden(true)
                    Text(target.name)
                        .font(.medeo(15, weight: .medium, relativeTo: .subheadline))
                        .foregroundStyle(Palette.ink)
                        .lineLimit(1)
                    Image.app("chevron.up.chevron.down")
                        .font(.caption)
                        .foregroundStyle(Palette.iron)
                        .accessibilityHidden(true)
                }
                .padding(.horizontal, 10)
                .frame(minHeight: Metrics.minTapTarget)
                .contentShape(.rect)
            }
            .accessibilityLabel(Text("Log again to \(target.name)"))
            .accessibilityHint(Text("Changes the card Log again saves to"))
        }
    }

    // MARK: Pills

    private func pill(_ item: QuickLogItem, target: Card) -> some View {
        let payment = item.template
        let title = store.displayTitle(for: payment)
        let amount = payment.amount.formatted(locale: locale)
        let alternatives = store.quickLogAlternatives(for: item, excluding: target.id)
        return Button {
            store.quickLog(payment, to: target.id, allowTracked: store.quickLogCards.count <= 1)
        } label: {
            HStack(spacing: 8) {
                Image.app(store.categorySymbol(payment.category))
                    .font(.rowDetail)
                    .foregroundStyle(Palette.violetText)
                    .frame(width: badgeSize, height: badgeSize)
                    .background(Palette.lavender, in: .circle)
                    .accessibilityHidden(true)
                if !store.sharing.isActive, store.favorite(for: payment) != nil {
                    Image.app("star.fill")
                        .font(.caption)
                        .foregroundStyle(Palette.violetText)
                        .accessibilityLabel(Text("Favorite"))
                }
                Text(title)
                    .font(.rowTitle)
                    .foregroundStyle(Palette.ink)
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .frame(maxWidth: titleMaxWidth, alignment: .leading)
                    .fixedSize(horizontal: true, vertical: false)
                Text(isMasked ? "••••••" : amount)
                    .font(.rowValue)
                    .foregroundStyle(Palette.iron)
                    .lineLimit(1)
                    .fixedSize()
            }
            .padding(.leading, 6)
            .padding(.trailing, 14)
            .frame(minHeight: Metrics.minTapTarget)
            .background(Palette.paper, in: .capsule)
            .contentShape(.capsule)
        }
        .buttonStyle(.pressableAction)
        .contextMenu {
            if !store.sharing.isActive, !store.isWriteBlocked {
                if let favorite = store.favorite(for: payment) {
                    Button { favoriteEditor = favorite } label: {
                        Label { Text("Edit favorite") } icon: { Image.app("star") }
                    }
                    Button { favoriteFailed = !store.removeFavorite(id: favorite.id) } label: {
                        Label { Text("Remove favorite") } icon: { Image.app("star.slash") }
                    }
                } else if FavoritePayment.canSave(payment) {
                    Button { favoriteEditor = FavoritePayment(note: payment.note, amount: payment.amount, category: payment.category) } label: {
                        Label { Text("Save as favorite") } icon: { Image.app("star") }
                    }
                }
            }
            // The card a tap uses, named here too, then the others for just this once.
            Button { store.quickLog(payment, to: target.id) } label: {
                Label { Text("Log to \(target.name)") } icon: { Image.app("checkmark") }
            }
            ForEach(alternatives) { card in
                Button { store.quickLog(payment, to: card.id) } label: {
                    Label { Text("Log to \(card.name)") } icon: { Image.app("creditcard") }
                }
            }
            Button {
                var draft = payment
                draft.cardID = target.id
                onEditAmount(draft)
            } label: {
                Label { Text("Edit amount") } icon: { Image.app("pencil") }
            }
        }
        .accessibilityLabel(Text(isMasked ? AppLanguage.localized("Log \(title) again", locale: locale) : AppLanguage.localized("Log \(title), \(amount), to \(target.name) again", locale: locale)))
        .accessibilityHint(Text("Saves it now. Touch and hold for more."))
    }

    private func balance(of card: Card) -> String {
        isMasked ? "••••••" : store.balance(of: card).formatted(locale: locale)
    }
}
