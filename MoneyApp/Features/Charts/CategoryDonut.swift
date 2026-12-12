import Charts
import SwiftUI

enum CategoryChartMode: String, CaseIterable, Identifiable {
    case circular, linear
    var id: Self { self }
    var title: LocalizedStringResource { self == .circular ? "Circular" : "Linear" }
    var icon: String { self == .circular ? "chart.pie" : "chart.bar.xaxis" }
}

struct CategoryBreakdownCard: View {
    @Environment(MoneyStore.self) private var store
    let slices: [ChartsModel.Slice]
    let currencyCode: String
    let mode: CategoryChartMode
    @Binding var selectedCategory: SpendCategory?
    @Environment(\.locale) private var locale
    @Environment(\.accessibilityDifferentiateWithoutColor) private var withoutColor
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            if mode == .circular {
                CategoryDonut(slices: slices, currencyCode: currencyCode, selectedCategory: $selectedCategory)
                    .transition(.opacity)
            } else {
                LinearCategoryBar(slices: slices, currencyCode: currencyCode, selectedCategory: $selectedCategory)
                    .transition(.opacity)
            }
            if mode == .circular {
            ForEach(slices) { slice in
                Button {
                    withAnimation(reduceMotion ? .appSmooth : .appSnappy) {
                        selectedCategory = selectedCategory == slice.category ? nil : slice.category
                    }
                } label: {
                    let layout = dynamicTypeSize.isAccessibilitySize
                        ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4))
                        : AnyLayout(HStackLayout(spacing: 8))
                    layout {
                        HStack(spacing: 8) {
                        RoundedRectangle(cornerRadius: Metrics.swatchRadius)
                            .fill(ChartStyle.fill(for: slice.category, withoutColor: withoutColor, scheme: scheme, custom: store.categoryDetails(slice.category)))
                            .frame(width: 12, height: 12)
                            .accessibilityHidden(true)
                        Image.app(store.categorySymbol(slice.category))
                            .accessibilityHidden(true)
                        Text(store.categoryName(slice.category, locale: locale))
                            .font(.rowDetail)
                        }
                        if !dynamicTypeSize.isAccessibilitySize { Spacer(minLength: 4) }
                        VStack(alignment: dynamicTypeSize.isAccessibilitySize ? .leading : .trailing, spacing: 2) {
                            Text(Money(minorUnits: slice.total, currencyCode: currencyCode).formatted(locale: locale))
                                .font(.rowValue)
                                .layoutPriority(1)
                            Text(share(slice))
                                .font(.caption)
                                .foregroundStyle(Palette.iron)
                        }
                        .layoutPriority(1)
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
        }
        .padding(.vertical, 8)
        .haptic(.selection, trigger: selectedCategory)

    }

    private func share(_ slice: ChartsModel.Slice) -> String {
        ChartsModel.categoryShare(slice, in: slices).formatted(.percent.precision(.fractionLength(0...1)))
    }
}

private struct CategoryReadout: View {
    @Environment(MoneyStore.self) private var store
    let slices: [ChartsModel.Slice]
    let currencyCode: String
    let selectedCategory: SpendCategory?
    @Environment(\.locale) private var locale

    var body: some View {
        let selected = slices.first { $0.category == selectedCategory }
        let total = slices.reduce(0) { $0.addingClamped($1.total) }
        VStack(spacing: 2) {
            Image.app(selected.map { store.categorySymbol($0.category) } ?? "chart.pie")
                .font(.caption)
                .opacity(selected == nil ? 0 : 1)
                .accessibilityHidden(true)
            Text(selected.map { store.categoryName($0.category, locale: locale) } ?? AppLanguage.localized("Total", locale: locale))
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
    @Environment(MoneyStore.self) private var store
    let slices: [ChartsModel.Slice]
    let currencyCode: String
    @Binding var selectedCategory: SpendCategory?
    @Environment(\.locale) private var locale
    @Environment(\.accessibilityDifferentiateWithoutColor) private var withoutColor
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var selectedAngle: Int?
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @ScaledMetric(relativeTo: .body) private var chartHeight: CGFloat = 220

    var body: some View {
        VStack(spacing: 8) {
            if dynamicTypeSize.isAccessibilitySize {
                CategoryReadout(slices: slices, currencyCode: currencyCode, selectedCategory: selectedCategory)
            }
            chart
                .frame(height: chartHeight)
        }
    }

    private var chart: some View {
        Chart(slices) { slice in
            SectorMark(angle: .value("Spent", slice.total), innerRadius: .ratio(0.68), angularInset: 2)
                .cornerRadius(Metrics.chartMarkRadius)
                .foregroundStyle(ChartStyle.fill(for: slice.category, withoutColor: withoutColor, scheme: colorScheme, custom: store.categoryDetails(slice.category)))
                .accessibilityLabel(Text(store.categoryName(slice.category, locale: locale)))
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
                    withAnimation(reduceMotion ? .appSmooth : .appSnappy) {
                        selectedCategory = selectedCategory == slice.category ? nil : slice.category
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
    @Environment(MoneyStore.self) private var store
    let slices: [ChartsModel.Slice]
    let currencyCode: String
    @Binding var selectedCategory: SpendCategory?
    @Environment(\.locale) private var locale
    @Environment(\.accessibilityDifferentiateWithoutColor) private var withoutColor
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        let total = slices.reduce(0) { $0.addingClamped($1.total) }
        let selected = slices.first { $0.category == selectedCategory }
        VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 4) {
                Text("Total")
                    .font(.caption)
                    .foregroundStyle(Palette.iron)
                Text(money(total))
                    .font(.tileValue)
                    .fixedSize(horizontal: false, vertical: true)
                if let selected {
                    Label { Text("\(store.categoryName(selected.category, locale: locale)) · \(money(selected.total)) · \(share(selected).formatted(.percent.precision(.fractionLength(0...1))))") } icon: {
                        Image.app(store.categorySymbol(selected.category))
                    }
                    .font(.rowDetail)
                    .foregroundStyle(Palette.iron)
                }
            }
            ForEach(slices.sorted { $0.total > $1.total }) { slice in
                Button {
                    withAnimation(reduceMotion ? nil : .appSnappy) {
                        selectedCategory = selectedCategory == slice.category ? nil : slice.category
                    }
                } label: {
                    VStack(alignment: .leading, spacing: 8) {
                        let layout = dynamicTypeSize.isAccessibilitySize
                            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4))
                            : AnyLayout(HStackLayout(spacing: 8))
                        layout {
                            Label { Text(store.categoryName(slice.category, locale: locale)) } icon: {
                                Image.app(store.categorySymbol(slice.category))
                                    .frame(width: 24)
                            }
                            .font(.rowDetail)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            VStack(alignment: dynamicTypeSize.isAccessibilitySize ? .leading : .trailing, spacing: 2) {
                                Text(money(slice.total))
                                    .font(.rowValue)
                                Text(share(slice).formatted(.percent.precision(.fractionLength(0...1))))
                                    .font(.caption)
                                    .foregroundStyle(Palette.iron)
                            }
                        }
                        GeometryReader { proxy in
                            ZStack(alignment: .leading) {
                                Capsule().fill(Palette.bone)
                                Capsule()
                                    .fill(ChartStyle.fill(for: slice.category, withoutColor: withoutColor, scheme: scheme, custom: store.categoryDetails(slice.category)))
                                    .frame(width: proxy.size.width * CGFloat(share(slice)))
                                    .opacity(selectedCategory == nil || selectedCategory == slice.category ? 1 : 0.28)
                            }
                        }
                        .frame(height: 10)
                        .accessibilityHidden(true)
                    }
                    .foregroundStyle(Palette.ink)
                    .frame(minHeight: Metrics.minTapTarget)
                    .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityElement(children: .combine)
                .accessibilityAddTraits(selectedCategory == slice.category ? .isSelected : [])
            }
        }
    }

    private func share(_ slice: ChartsModel.Slice) -> Double {
        min(1, max(0, ChartsModel.categoryShare(slice, in: slices)))
    }

    private func money(_ minorUnits: Int) -> String {
        Money(minorUnits: minorUnits, currencyCode: currencyCode).formatted(locale: locale)
    }
}
