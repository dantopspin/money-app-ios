import Accessibility
import SwiftUI

/// One payment: what for, note, card, amount. Long notes truncate; amounts never do.
/// At accessibility text sizes the amount moves under the title and nothing truncates.
/// VoiceOver hears "Coffee, spent £4.50"; the rest is one swipe down (More Content).
struct PaymentRow: View {
    let payment: Payment
    var isMasked = false
    @AppStorage("today.maskBalances") private var globalMask = false
    private var hidesAmount: Bool { isMasked || globalMask }
    var hidesDuplicateSubtitle = false
    @Environment(MoneyStore.self) private var store
    @Environment(\.locale) private var locale
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        let isLarge = dynamicTypeSize.isAccessibilitySize
        let title = store.displayTitle(for: payment)
        let rowSubtitle = subtitle
        let formatted = hidesAmount ? "" : payment.amount.formatted(locale: locale)
        let layout = isLarge
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4))
            : AnyLayout(HStackLayout(spacing: Metrics.rowSpacing))

        layout {
            HStack(spacing: Metrics.rowSpacing) {
                PaymentIcon(kind: payment.kind, category: payment.category, custom: store.categoryDetails(payment.category))

                VStack(alignment: .leading, spacing: Metrics.rowTextSpacing) {
                    Text(title)
                        .font(.rowTitle)
                        .foregroundStyle(Palette.ink)
                        .lineLimit(isLarge ? 3 : 1)
                    if !hidesDuplicateSubtitle || rowSubtitle != title {
                        Text(rowSubtitle)
                            .font(.rowDetail)
                            .foregroundStyle(Palette.iron)
                            .lineLimit(isLarge ? 3 : 1)
                    }
                }
            }

            if !isLarge {
                Spacer(minLength: 8)
            }

            Text(hidesAmount ? "••••••" : amountText(formatted: formatted))
                .font(.rowValue)
                .foregroundStyle(payment.kind == .moneyIn ? Palette.ok : Palette.ink)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .monospacedDigit()
                .layoutPriority(1)
        }
        .frame(minHeight: Metrics.minTapTarget)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text("\(title), \(spokenAmount(formatted: formatted))"))
        // The key form is the overload that takes an optional value; nil rows are left out.
        .accessibilityCustomContent(AccessibilityCustomContentKey("What for"), Text(store.categoryName(payment.category, locale: locale)), importance: .high)
        .accessibilityCustomContent(AccessibilityCustomContentKey("Card"), cardName.map { Text($0) })
        .accessibilityCustomContent(AccessibilityCustomContentKey("To card"), destinationCardName.map { Text($0) })
        .accessibilityCustomContent(AccessibilityCustomContentKey("Time"), Text(payment.date, format: .dateTime.hour().minute()))
        .accessibilityCustomContent(AccessibilityCustomContentKey("Added by"), payment.addedBy.map { Text($0) })
    }

    private func amountText(formatted: String) -> String {
        switch payment.kind {
        // Every case returns explicitly: one of them is more than a single
        // expression, so the implicit-return form doesn't compile here.
        case .moneyIn: return "+\(formatted)"
        case .moneyOut: return "−\(formatted)"
        case .move:
            if let received = payment.destinationAmount, received.currencyCode != payment.amount.currencyCode {
                return "\(formatted) → \(received.formatted(locale: locale))"
            }
            return formatted
        }
    }

    /// Words, not a minus sign: "spent £4.50", "received £1,200".
    private func spokenAmount(formatted: String) -> String {
        if hidesAmount { return AppLanguage.localized("Hidden", locale: locale) }
        switch payment.kind {
        case .moneyIn: return AppLanguage.localized("received \(formatted)", locale: locale)
        case .moneyOut: return AppLanguage.localized("spent \(formatted)", locale: locale)
        case .move:
            if let received = payment.destinationAmount, received.currencyCode != payment.amount.currencyCode {
                return AppLanguage.localized("moved \(formatted) to \(received.formatted(locale: locale))", locale: locale)
            }
            return AppLanguage.localized("moved \(formatted)", locale: locale)
        }
    }

    private var cardName: String? {
        store.card(id: payment.cardID)?.name
    }

    private var destinationCardName: String? {
        guard payment.kind == .move, let id = payment.destinationCardID else { return nil }
        return store.card(id: id)?.name
    }

    /// What for, and whose card when that tells you something.
    ///
    /// This used to carry the time as well. Three facts in one line truncated at
    /// default text size ("Eating out, Everyday, 12:1…") while the amount column
    /// kept its full width. Rows already sit under a day heading, so the time is
    /// the least of the three; VoiceOver still reads it from custom content, and
    /// tapping the row shows it in full.
    private var subtitle: String {
        if payment.kind == .move {
            let from = cardName ?? AppLanguage.localized("Unknown account", locale: locale)
            let to = payment.destinationCardID.flatMap { store.card(id: $0)?.name } ?? AppLanguage.localized("Unknown destination", locale: locale)
            return "\(from) → \(to)"
        }
        let category = store.categoryName(payment.category, locale: locale)
        // One card means naming it on every row says nothing.
        let source = payment.addedBy ?? (store.cards.count > 1 ? cardName : nil)
        return [category, source].compactMap(\.self).formatted(.list(type: .and, width: .narrow))
    }
}
