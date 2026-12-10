import SwiftUI

struct CategoryLimitRow: View {
    @Environment(MoneyStore.self) private var store
    let row: CategoryLimit
    @Environment(\.locale) private var locale
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        let layout = dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4))
            : AnyLayout(HStackLayout())

        VStack(alignment: .leading, spacing: 8) {
            layout {
                Label { Text(store.categoryName(row.category, locale: locale)) } icon: { Image.app(store.categorySymbol(row.category)).frame(width: 24) }
                    .font(.rowTitle)
                if !dynamicTypeSize.isAccessibilitySize { Spacer(minLength: 8) }
                Text("\(money(row.spent)) of \(money(row.limit))")
                    .font(.rowDetail)
                    .foregroundStyle(Palette.iron)
                    .lineLimit(dynamicTypeSize.isAccessibilitySize ? nil : 1)
                    .minimumScaleFactor(0.8)
                    .layoutPriority(1)
            }
            ProgressView(value: min(1, row.fraction))
                .tint(tint)
        }
        .padding(.vertical, 4)
        .accessibilityElement(children: .combine)
    }

    private var tint: Color {
        if row.fraction > 1 { Palette.over } else if row.isNearLimit { Palette.care } else { Palette.violet }
    }

    private func money(_ minor: Int) -> String {
        Money(minorUnits: minor, currencyCode: row.currencyCode).formatted(locale: locale, showsFraction: false)
    }
}
