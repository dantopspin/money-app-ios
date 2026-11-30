import Charts
import SwiftUI

struct CategoryDonut: View {
    let slices: [ChartsModel.Slice]
    let currencyCode: String
    @Environment(\.locale) private var locale
    @Environment(\.accessibilityDifferentiateWithoutColor) private var withoutColor
    @Environment(\.colorScheme) private var colorScheme
    @State private var selectedAngle: Int?

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Chart(slices) { slice in
                SectorMark(
                    angle: .value("Spent", slice.total),
                    innerRadius: .ratio(0.62),
                    angularInset: 2
                )
                .cornerRadius(Metrics.chartMarkRadius)
                // Our own colour per category, plus a pattern when colour can't carry it alone.
                .foregroundStyle(ChartStyle.fill(for: slice.category, withoutColor: withoutColor, scheme: colorScheme))
                .accessibilityLabel(Text(slice.category.title))
                .accessibilityValue(Text(money(slice.total)))
                .opacity(selected == nil || selected == slice ? 1 : 0.4)
            }
            .chartLegend(.hidden)
            .chartAngleSelection(value: $selectedAngle)
            .chartBackground { _ in
                VStack(spacing: 2) {
                    Text(selected.map { String(localized: $0.category.title) } ?? String(localized: "Total"))
                        .font(.caption)
                        .foregroundStyle(Palette.iron)
                    Text(money(selected?.total ?? total))
                        .font(.rowValue)
                        .contentTransition(.opacity)
                }
            }
            .frame(height: 220)
            .haptic(.selection, trigger: selected)

            ForEach(slices) { slice in
                HStack {
                    // The legend swatch matches the slice, pattern included.
                    RoundedRectangle(cornerRadius: Metrics.swatchRadius)
                        .fill(ChartStyle.fill(for: slice.category, withoutColor: withoutColor, scheme: colorScheme))
                        .frame(width: 12, height: 12)
                        .accessibilityHidden(true)
                    Label(slice.category.title, systemImage: slice.category.systemImage)
                        .font(.rowDetail)
                    Spacer()
                    Text(money(slice.total))
                        .font(.rowValue)
                }
            }
        }
        .padding(.vertical, 8)
    }

    private var total: Int {
        slices.reduce(0) { $0 + $1.total }
    }

    /// Maps the selected angle value back to the slice it falls in.
    private var selected: ChartsModel.Slice? {
        guard let selectedAngle else { return nil }
        var running = 0
        for slice in slices {
            running += slice.total
            if selectedAngle <= running { return slice }
        }
        return nil
    }

    private func money(_ minor: Int) -> String {
        Money(minorUnits: minor, currencyCode: currencyCode).formatted(locale: locale, showsFraction: false)
    }
}
