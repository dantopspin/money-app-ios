import SwiftUI

/// The design board's vertical stack: All cards, then each card, overlapping so
/// each shows its top strip, like Apple Wallet. Tap one and it rises to the top,
/// its latest payments slide in under it and the rest tuck away at the bottom.
/// Tap it again, or Done, to put it back.
struct TodayCardStack: View {
    let cards: [CardSummary]
    @Binding var raised: CardFilter?
    let onNewCard: @MainActor () -> Void
    let onEdit: @MainActor (CardFilter) -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private let cardHeight: CGFloat = 196
    private let peek: CGFloat = 56
    /// Where the other cards wait while one is raised.
    private let tuckedTop: CGFloat = 400

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            header
            ZStack(alignment: .top) {
                ForEach(Array(cards.enumerated()), id: \.element.id) { index, card in
                    cardButton(card, index: index)
                }
                if let raised {
                    RaisedCardPayments(filter: raised)
                        .padding(.top, cardHeight + 12)
                        .transition(reduceMotion ? .opacity : .move(edge: .bottom).combined(with: .opacity))
                }
            }
            .frame(height: stackHeight, alignment: .top)
        }
        .animation(reduceMotion ? .appSmooth : .appCard, value: raised)
        .haptic(.selection, trigger: raised)
    }

    private var header: some View {
        HStack {
            Text(raisedName ?? String(localized: "Cards"))
                .font(.sectionTitle)
                .contentTransition(.opacity)
                .accessibilityAddTraits(.isHeader)
            Spacer()
            Button {
                if raised == nil { onNewCard() } else { raised = nil }
            } label: {
                Group {
                    if raised == nil {
                        Label { Text("Card") } icon: { Image.app("plus") }
                    } else {
                        Text("Done")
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
            .buttonStyle(.pressable)
            .accessibilityLabel(raised == nil ? Text("New card") : Text("Done"))
        }
    }

    private func cardButton(_ card: CardSummary, index: Int) -> some View {
        let position = placement(of: card, index: index)
        return Button {
            raised = raised == card.id ? nil : card.id
        } label: {
            StackCardFace(card: card, height: cardHeight)
        }
        .buttonStyle(.pressable)
        .scaleEffect(position.scale, anchor: .top)
        .offset(y: position.top)
        .zIndex(position.z)
        .contextMenu {
            if card.id != .all {
                Button { onEdit(card.id) } label: {
                    Label { Text("Edit card") } icon: { Image.app("pencil") }
                }
            }
            Button(action: onNewCard) {
                Label { Text("New card") } icon: { Image.app("plus") }
            }
        }
        .accessibilityLabel(Text("\(card.name), \(card.balance.formatted())"))
        .accessibilityHint(raised == card.id ? Text("Puts the card back") : Text("Shows its payments"))
        .accessibilityAddTraits(raised == card.id ? .isSelected : [])
    }

    /// The board's positions: stacked by `peek` at rest; raised card on top and the
    /// others tucked under the payments, each a little smaller.
    private func placement(of card: CardSummary, index: Int) -> (top: CGFloat, scale: CGFloat, z: Double) {
        guard let raised else { return (CGFloat(index) * peek, 1, Double(index)) }
        if card.id == raised { return (0, 1, 100) }
        let behind = cards.prefix(index).filter { $0.id != raised }.count
        return (tuckedTop + CGFloat(behind) * 10, 0.92 - CGFloat(behind) * 0.03, Double(50 - behind))
    }

    private var stackHeight: CGFloat {
        raised == nil ? cardHeight + CGFloat(max(0, cards.count - 1)) * peek : tuckedTop + 56
    }

    private var raisedName: String? {
        cards.first { $0.id == raised }?.name
    }
}

/// One card in the stack: name and balance along the top strip (the part that
/// shows when stacked), and a caption at the bottom.
private struct StackCardFace: View {
    let card: CardSummary
    let height: CGFloat
    @Environment(\.locale) private var locale

    var body: some View {
        VStack(alignment: .leading) {
            HStack(alignment: .firstTextBaseline) {
                Text(card.name)
                    .font(.medeo(17, weight: .semibold, relativeTo: .body))
                    .lineLimit(1)
                Spacer(minLength: 8)
                Text(card.balance.formatted(locale: locale))
                    .font(.medeo(17, weight: .semibold, relativeTo: .body))
                    .monospacedDigit()
                    .lineLimit(1)
                    .rollingNumber(card.balance.minorUnits)
            }
            Spacer()
            Text(caption)
                .font(.rowDetail)
                .opacity(0.6)
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 18)
        .frame(maxWidth: .infinity)
        .frame(height: height)
        .foregroundStyle(card.tint.foreground)
        .background(card.tint.background, in: .rect(cornerRadius: Metrics.cardRadius))
        .contentShape(.rect(cornerRadius: Metrics.cardRadius))
    }

    private var caption: String {
        if let caption = card.caption { return caption }
        if let lastFour = card.lastFour { return "•• \(lastFour)" }
        return String(localized: "Money you have")
    }
}

/// Under a raised card: its three latest payments.
private struct RaisedCardPayments: View {
    let filter: CardFilter
    @Environment(MoneyStore.self) private var store

    var body: some View {
        let payments = Array(store.payments.filter { filter.includes($0) }.sorted { $0.date > $1.date }.prefix(3))
        VStack(spacing: 0) {
            if payments.isEmpty {
                Text("No payments on this card yet.")
                    .font(.rowDetail)
                    .foregroundStyle(Palette.iron)
                    .frame(maxWidth: .infinity, minHeight: 58)
            } else {
                ForEach(payments) { payment in
                    PaymentRow(payment: payment)
                        .padding(.horizontal, 16)
                    if payment.id != payments.last?.id {
                        Rectangle().fill(Palette.ink.opacity(0.08)).frame(height: 0.5).padding(.leading, 16)
                    }
                }
            }
        }
        .background(Palette.paper, in: .rect(cornerRadius: Metrics.cardRadius))
    }
}
