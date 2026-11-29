import Charts
import SwiftUI

struct CategoryDonut: View {
    let slices: [ChartsModel.Slice]
    let currencyCode: String
    @Environment(\.locale) private var locale
    @State private var selectedAngle: Int?

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Chart(slices) { slice in
                SectorMark(
                    angle: .value("Spent", slice.total),
                    innerRadius: .ratio(0.62),
                    angularInset: 2
                )
                .cornerRadius(4)
                .foregroundStyle(by: .value("What for", String(localized: slice.category.title)))
                .opacity(selected == nil || selected == slice ? 1 : 0.4)
            }
            .chartLegend(.hidden)
            .chartAngleSelection(value: $selectedAngle)
            .chartBackground { _ in
                VStack(spacing: 2) {
                    Text(selected.map { String(localized: $0.category.title) } ?? String(localized: "Total"))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Text(money(selected?.total ?? total))
                        .font(.rowValue)
                        .contentTransition(.numericText())
                }
            }
            .frame(height: 220)
            .sensoryFeedback(.selection, trigger: selected)

            ForEach(slices) { slice in
                HStack {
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
