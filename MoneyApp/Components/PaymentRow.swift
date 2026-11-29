import SwiftUI

/// One payment: what for, note, card, amount. Long notes truncate; amounts never do.
struct PaymentRow: View {
    let payment: Payment
    @Environment(MoneyStore.self) private var store
    @Environment(\.locale) private var locale

    var body: some View {
        HStack(spacing: Metrics.rowSpacing) {
            CategoryIcon(systemImage: payment.category.systemImage)

            VStack(alignment: .leading, spacing: 2) {
                Text(payment.displayTitle)
                    .font(.rowTitle)
                    .foregroundStyle(Palette.ink)
                    .lineLimit(1)
                Text(subtitle)
                    .font(.rowDetail)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }

            Spacer(minLength: 8)

            Text(amountText)
                .font(.rowValue)
                .foregroundStyle(payment.kind == .moneyIn ? Palette.ok : Palette.ink)
                .lineLimit(1)
                .layoutPriority(1)
        }
        .frame(minHeight: Metrics.minTapTarget)
        .accessibilityElement(children: .combine)
    }

    private var amountText: String {
        let formatted = payment.amount.formatted(locale: locale)
        return switch payment.kind {
        case .moneyIn: "+\(formatted)"
        case .moneyOut: "−\(formatted)"
        case .move: formatted
        }
    }

    private var subtitle: String {
        let category = String(localized: payment.category.title)
        let cardName = payment.addedBy ?? store.card(id: payment.cardID)?.name
        let time = payment.date.formatted(date: .omitted, time: .shortened)
        return [category, cardName, time].compactMap(\.self).formatted(.list(type: .and, width: .narrow))
    }
}
