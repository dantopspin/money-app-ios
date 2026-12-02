import Charts
import SwiftUI

enum CategoryChartMode: String, CaseIterable, Identifiable {
    case circular, linear
    var id: Self { self }
    var title: LocalizedStringResource { self == .circular ? "Circular" : "Linear" }
    var icon: String { self == .circular ? "chart.pie" : "chart.bar.xaxis" }
}

struct CategoryBreakdownCard: View {
    let slices: [ChartsModel.Slice]
    let currencyCode: String
    let mode: CategoryChartMode
    @Binding var selectedCategory: SpendCategory?
    @Environment(\.locale) private var locale
    @Environment(\.accessibilityDifferentiateWithoutColor) private var withoutColor
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            if mode == .circular {
                CategoryDonut(slices: slices, currencyCode: currencyCode, selectedCategory: $selectedCategory)
                    .transition(.opacity)
            } else {
                LinearCategoryBar(slices: slices, currencyCode: currencyCode, selectedCategory: $selectedCategory)
                    .transition(.opacity)
            }
            ForEach(slices) { slice in
                Button {
                    withAnimation(reduceMotion ? .appSmooth : .appSnappy) {
                        selectedCategory = selectedCategory == slice.category ? nil : slice.category
                    }
                } label: {
                    HStack(spacing: 8) {
                        RoundedRectangle(cornerRadius: Metrics.swatchRadius)
                            .fill(ChartStyle.fill(for: slice.category, withoutColor: withoutColor, scheme: scheme))
                            .frame(width: 12, height: 12)
                            .accessibilityHidden(true)
                        Image.app(slice.category.systemImage)
                            .accessibilityHidden(true)
                        Text(slice.category.title)
                            .font(.rowDetail)
                        Spacer(minLength: 4)
                        VStack(alignment: .trailing, spacing: 2) {
                            Text(Money(minorUnits: slice.total, currencyCode: currencyCode).formatted(locale: locale))
                                .font(.rowValue)
                            Text(share(slice.total))
                                .font(.caption)
                                .foregroundStyle(Palette.iron)
                        }
                    }
                    .foregroundStyle(Palette.ink)
                    .frame(minHeight: Metrics.minTapTarget)
                    .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(selectedCategory == slice.category ? .isSelected : [])
                .id(slice.category)
            }
        }
        .padding(.vertical, 8)
        .haptic(.selection, trigger: selectedCategory)
        .onChange(of: slices) {
            if let selectedCategory, !slices.contains(where: { $0.category == selectedCategory }) {
                self.selectedCategory = nil
            }
        }
    }

    private func share(_ amount: Int) -> String {
        let total = slices.reduce(0.0) { $0 + Double($1.total) }
        return (total > 0 ? Double(amount) / total : 0).formatted(.percent.precision(.fractionLength(0)))
    }
}

private struct CategoryReadout: View {
    let slices: [ChartsModel.Slice]
    let currencyCode: String
    let selectedCategory: SpendCategory?
    @Environment(\.locale) private var locale

    var body: some View {
        let selected = slices.first { $0.category == selectedCategory }
        let total = slices.reduce(0) { $0.addingClamped($1.total) }
        VStack(spacing: 2) {
            if let selected {
                Image.app(selected.category.systemImage)
                    .accessibilityHidden(true)
                Text(selected.category.title)
                    .font(.caption)
                    .foregroundStyle(Palette.iron)
            } else {
                Text("Total")
                    .font(.caption)
                    .foregroundStyle(Palette.iron)
            }
            Text(Money(minorUnits: selected?.total ?? total, currencyCode: currencyCode).formatted(locale: locale))
                .font(.rowValue)
                .minimumScaleFactor(0.5)
                .lineLimit(1)
                .contentTransition(.numericText())
            if let selected, total > 0 {
                Text((Double(selected.total) / Double(total)).formatted(.percent.precision(.fractionLength(0))))
                    .font(.caption)
                    .foregroundStyle(Palette.iron)
            }
        }
        .accessibilityElement(children: .combine)
    }
}

struct CategoryDonut: View {
    let slices: [ChartsModel.Slice]
    let currencyCode: String
    @Binding var selectedCategory: SpendCategory?
    @Environment(\.locale) private var locale
    @Environment(\.accessibilityDifferentiateWithoutColor) private var withoutColor
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var selectedAngle: Int?

    var body: some View {
        Chart(slices) { slice in
            SectorMark(angle: .value("Spent", slice.total), innerRadius: .ratio(0.68), angularInset: 2)
                .cornerRadius(Metrics.chartMarkRadius)
                .foregroundStyle(ChartStyle.fill(for: slice.category, withoutColor: withoutColor, scheme: colorScheme))
                .accessibilityLabel(Text(slice.category.title))
                .accessibilityValue(Text(Money(minorUnits: slice.total, currencyCode: currencyCode).formatted(locale: locale)))
                .opacity(selectedCategory == nil || selectedCategory == slice.category ? 1 : 0.28)
        }
        .chartLegend(.hidden)
        .chartAngleSelection(value: $selectedAngle)
        .onChange(of: selectedAngle) {
            guard let angle = selectedAngle else { return }
            defer { selectedAngle = nil }
            var running = 0
            for slice in slices {
                running = running.addingClamped(slice.total)
                if angle < running {
                    withAnimation(reduceMotion ? .appSmooth : .appSnappy) {
                        selectedCategory = selectedCategory == slice.category ? nil : slice.category
                    }
                    break
                }
            }
        }
        .chartBackground { proxy in
            GeometryReader { geometry in
                if let frame = proxy.plotFrame {
                    let rect = geometry[frame]
                    CategoryReadout(slices: slices, currencyCode: currencyCode, selectedCategory: selectedCategory)
                        .frame(width: rect.width * 0.58)
                        .position(x: rect.midX, y: rect.midY)
                }
            }
        }
        .frame(height: 220)
    }
}

struct LinearCategoryBar: View {
    let slices: [ChartsModel.Slice]
    let currencyCode: String
    @Binding var selectedCategory: SpendCategory?
    @Environment(\.accessibilityDifferentiateWithoutColor) private var withoutColor
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var dragCategory: SpendCategory?

    var body: some View {
        VStack(spacing: 16) {
            CategoryReadout(slices: slices, currencyCode: currencyCode, selectedCategory: selectedCategory)
                .frame(maxWidth: .infinity)
            GeometryReader { proxy in
                let widths = widths(for: proxy.size.width)
                HStack(spacing: 0) {
                    ForEach(Array(slices.enumerated()), id: \.element.category) { index, slice in
                        Button {
                            choose(slice.category, toggle: true)
                        } label: {
                            Rectangle()
                                .fill(ChartStyle.fill(for: slice.category, withoutColor: withoutColor, scheme: scheme))
                                .opacity(selectedCategory == nil || selectedCategory == slice.category ? 1 : 0.28)
                                .frame(width: widths[index])
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(Text(slice.category.title))
                        .accessibilityAddTraits(selectedCategory == slice.category ? .isSelected : [])
                    }
                }
                .clipShape(.capsule)
                .simultaneousGesture(
                    DragGesture(minimumDistance: 4)
                        .onChanged { value in
                            let x = min(max(0, value.location.x), max(0, proxy.size.width - 0.01))
                            var edge: CGFloat = 0
                            for (index, width) in widths.enumerated() {
                                edge += width
                                if x < edge {
                                    let category = slices[index].category
                                    if dragCategory != category {
                                        dragCategory = category
                                        choose(category, toggle: false)
                                    }
                                    break
                                }
                            }
                        }
                        .onEnded { _ in dragCategory = nil }
                )
            }
            .frame(height: 28)
        }
        .frame(minHeight: 220)
    }

    private func widths(for width: CGFloat) -> [CGFloat] {
        guard !slices.isEmpty else { return [] }
        let total = slices.reduce(0.0) { $0 + Double($1.total) }
        let minimum = min(4, width / CGFloat(slices.count))
        let rest = max(0, width - minimum * CGFloat(slices.count))
        return slices.map { minimum + rest * CGFloat(total > 0 ? Double($0.total) / total : 0) }
    }

    private func choose(_ category: SpendCategory, toggle: Bool) {
        withAnimation(reduceMotion ? .appSmooth : .appSnappy) {
            selectedCategory = toggle && selectedCategory == category ? nil : category
        }
    }
}
