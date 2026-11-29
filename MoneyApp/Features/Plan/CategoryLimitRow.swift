import SwiftUI

struct CategoryLimitRow: View {
    let row: CategoryLimit
    @Environment(\.locale) private var locale

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Label(row.category.title, systemImage: row.category.systemImage)
                    .font(.rowTitle)
                Spacer()
                Text("\(money(row.spent)) of \(money(row.limit))")
                    .font(.rowDetail)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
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
