import SwiftUI

/// One understood payment. Tap the category to change it; remove if it's wrong.
struct SpokenPaymentRow: View {
    @Binding var item: SpokenPayment
    let currencyCode: String
    let remove: @MainActor () -> Void
    @Environment(\.locale) private var locale

    var body: some View {
        HStack(spacing: Metrics.rowSpacing) {
            Menu {
                Picker("What for", selection: $item.category) {
                    ForEach(item.kind == .moneyIn ? SpendCategory.incoming : SpendCategory.spending) { category in
                        Label(category.title, systemImage: category.systemImage).tag(category)
                    }
                }
            } label: {
                CategoryIcon(systemImage: item.category.systemImage)
            }
            .accessibilityLabel(Text("What for: \(String(localized: item.category.title))"))

            VStack(alignment: .leading, spacing: 2) {
                Text(item.note.isEmpty ? String(localized: item.category.title) : item.note)
                    .font(.rowTitle)
                    .lineLimit(1)
                Text(detail)
                    .font(.rowDetail)
                    .foregroundStyle(Palette.iron)
                    .lineLimit(1)
            }

            Spacer(minLength: 8)

            Text(amountText)
                .font(.rowValue)
                .foregroundStyle(item.kind == .moneyIn ? Palette.ok : Palette.ink)
                .lineLimit(1)
                .layoutPriority(1)

            Button("Remove", systemImage: "xmark.circle.fill", action: remove)
                .labelStyle(.iconOnly)
                .foregroundStyle(Palette.iron)
                .frame(minWidth: Metrics.minTapTarget, minHeight: Metrics.minTapTarget)
        }
        .padding(.leading)
        .padding(.vertical, 6)
        .background(Palette.bone, in: .rect(cornerRadius: Metrics.tileRadius))
    }

    private var amountText: String {
        let formatted = Money(minorUnits: item.minorUnits, currencyCode: currencyCode).formatted(locale: locale)
        return item.kind == .moneyIn ? "+\(formatted)" : formatted
    }

    private var detail: String {
        let category = String(localized: item.category.title)
        guard let repeats = item.repeats else { return category }
        return "\(category) · \(String(localized: repeats.title))"
    }
}
