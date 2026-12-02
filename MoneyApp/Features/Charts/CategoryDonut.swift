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

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @ScaledMetric(relativeTo: .body) private var chartHeight: CGFloat = 220

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            if mode == .circular {
                CategoryDonut(slices: slices, currencyCode: currencyCode, selectedCategory: $selectedCategory)
                    .frame(height: chartHeight)
                    .transition(.opacity)
            } else {
                LinearCategoryBar(slices: slices, currencyCode: currencyCode, selectedCategory: $selectedCategory)
                    .frame(height: chartHeight)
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
                            Text(share(slice))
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

    }

    private func share(_ slice: ChartsModel.Slice) -> String {
        ChartsModel.categoryShare(slice, in: slices).formatted(.percent.precision(.fractionLength(0...1)))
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
            Image.app(selected?.category.systemImage ?? "chart.pie")
                .font(.caption)
                .opacity(selected == nil ? 0 : 1)
                .accessibilityHidden(true)
            Text(selected.map { String(localized: $0.category.title) } ?? String(localized: "Total"))
                .font(.caption)
                .lineLimit(1)
                .foregroundStyle(Palette.iron)
                .contentTransition(.opacity)
            Text(Money(minorUnits: selected?.total ?? total, currencyCode: currencyCode).formatted(locale: locale))
                .font(.rowValue)
                .minimumScaleFactor(0.5)
                .lineLimit(1)
                .contentTransition(.opacity)
            Text(selected.map { ChartsModel.categoryShare($0, in: slices).formatted(.percent.precision(.fractionLength(0...1))) } ?? "100%")
                .font(.caption)
                .foregroundStyle(Palette.iron)
                .opacity(selected == nil ? 0 : 1)
                .accessibilityHidden(selected == nil)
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
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        VStack(spacing: 8) {
            if dynamicTypeSize.isAccessibilitySize {
                CategoryReadout(slices: slices, currencyCode: currencyCode, selectedCategory: selectedCategory)
            }
            chart
        }
    }

    private var chart: some View {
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
            var running = 0
            for slice in slices {
                running = running.addingClamped(slice.total)
                if angle < running {
                    guard selectedCategory != slice.category else { return }
                    withAnimation(reduceMotion ? .appSmooth : .appSnappy) {
                        selectedCategory = slice.category
                    }
                    break
                }
            }
        }
        .onChange(of: selectedCategory) {
            if selectedCategory == nil { selectedAngle = nil }
        }
        .onChange(of: slices) { selectedAngle = nil }
        .chartBackground { proxy in
            GeometryReader { geometry in
                if !dynamicTypeSize.isAccessibilitySize, let frame = proxy.plotFrame {
                    let rect = geometry[frame]
                    CategoryReadout(slices: slices, currencyCode: currencyCode, selectedCategory: selectedCategory)
                        .frame(width: min(rect.width, rect.height) * 0.58, height: min(rect.width, rect.height) * 0.60)
                        .position(x: rect.midX, y: rect.midY)
                }
            }
        }
    }
}

struct LinearCategoryBar: View {
    let slices: [ChartsModel.Slice]
    let currencyCode: String
    @Binding var selectedCategory: SpendCategory?
    @Environment(\.accessibilityDifferentiateWithoutColor) private var withoutColor
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @GestureState private var isDragging = false

    var body: some View {
        VStack(spacing: 16) {
            CategoryReadout(slices: slices, currencyCode: currencyCode, selectedCategory: selectedCategory)
                .frame(maxWidth: .infinity)
            GeometryReader { proxy in
                let widths = widths(for: proxy.size.width)
                HStack(spacing: 0) {
                    ForEach(Array(slices.enumerated()), id: \.element.category) { index, slice in
                        Button {
                            if !isDragging { choose(slice.category, toggle: false) }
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
                        .updating($isDragging) { _, state, _ in state = true }
                        .onChanged { value in
                            let x = min(max(0, value.location.x), max(0, proxy.size.width - 0.01))
                            var edge: CGFloat = 0
                            for (index, width) in widths.enumerated() {
                                edge += width
                                if x < edge {
                                    let category = slices[index].category
                                    if selectedCategory != category {
                                        choose(category, toggle: false)
                                    }
                                    break
                                }
                            }
                        }
                )
            }
            .frame(height: 28)
        }
        .frame(maxHeight: .infinity)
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
