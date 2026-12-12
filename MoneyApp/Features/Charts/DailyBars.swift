import Charts
import SwiftUI

/// Everyday spending per day, with today's daily number as a reference line.
struct DailyBars: View {
    let days: [ChartsModel.DayTotal]
    let dailyAllowance: Int
    let currencyCode: String
    var referenceLabel: LocalizedStringResource = "Daily number"
    @Environment(\.locale) private var locale
    @Environment(\.calendar) private var calendar
    @Environment(\.accessibilityDifferentiateWithoutColor) private var withoutColor
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// How many stagger groups have grown from the baseline; nil until the first rise
    /// starts. Kept for the view's life, so a period change doesn't play it again.
    @State private var risenGroups: Int?
    @State private var selectedDay: Date?

    private var activeDay: ChartsModel.DayTotal? {
        guard let selectedDay else { return nil }
        return days.first { calendar.isDate($0.day, inSameDayAs: selectedDay) }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            if let activeDay {
                HStack {
                    Text(activeDay.day.formatted(.dateTime.weekday(.abbreviated).day().month().locale(locale)))
                        .font(.caption)
                        .foregroundStyle(Palette.iron)
                    Spacer()
                    Text(money(activeDay.total))
                        .font(.rowValue)
                        .monospacedDigit()
                        .foregroundStyle(dailyAllowance > 0 && activeDay.total > dailyAllowance ? Palette.careText : Palette.ink)
                }
                .accessibilityHidden(true)
            }
            Chart {
                ForEach(Array(days.enumerated()), id: \.element.id) { index, day in
                    let isOver = dailyAllowance > 0 && day.total > dailyAllowance
                    let isDimmed = activeDay != nil && activeDay?.id != day.id
                    BarMark(
                        x: .value("Day", day.day, unit: .day),
                        y: .value("Spent", major(hasRisen(index) ? day.total : 0)),
                        width: days.count == 1 ? .fixed(24) : .ratio(0.7)
                    )
                    .foregroundStyle(barFill(isOver: isOver))
                    .opacity(isDimmed ? 0.35 : 1)
                    .cornerRadius(Metrics.chartMarkRadius)
                    .accessibilityLabel(Text(day.day.formatted(.dateTime.weekday(.wide).day().month().locale(locale))))
                    .accessibilityValue(Text(isOver
                        ? AppLanguage.localized("\(money(day.total)), over \(AppLanguage.localized(referenceLabel, locale: locale))", locale: locale)
                        : "\(money(day.total))"))
                }
                if dailyAllowance > 0 {
                    RuleMark(y: .value(AppLanguage.localized(referenceLabel, locale: locale), major(dailyAllowance)))
                        .foregroundStyle(Palette.iron)
                        .lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 4]))
                        .annotation(position: .top, alignment: .leading) {
                            Text(referenceLabel)
                                .font(.caption)
                                .foregroundStyle(Palette.iron)
                        }
                }
                // Invisible, at the tallest bar: the scale is the finished chart's from the
                // first frame, so the axis and the reference line don't move while bars grow.
                RuleMark(y: .value("Scale", major(days.map(\.total).max() ?? 0)))
                    .opacity(0)
                    .accessibilityHidden(true)
            }
            .chartXSelection(value: $selectedDay)
            .chartYAxis {
                AxisMarks { value in
                    AxisGridLine()
                    AxisValueLabel {
                        if let amount = value.as(Double.self) {
                            Text(Money(major: Decimal(amount), currencyCode: currencyCode).compactFormatted(locale: locale))
                        }
                    }
                }
            }
            .accessibilityChartDescriptor(DailyBarsChartDescriptor(days: days, currencyCode: currencyCode, locale: locale))
            .frame(height: 200)
        }
        .padding(.vertical, 8)
        .haptic(.selection, trigger: activeDay?.id)
        // Restarts only when Reduce Motion changes: switched on, everything shows grown;
        // switched off again, it carries on from where it got to. Never on a new period.
        .task(id: reduceMotion) {
            await Self.rise(from: risenGroups, reduceMotion: reduceMotion) {
                try await Task.sleep(for: Self.stagger)
            } show: { groups in
                withAnimation(.appSmooth) { risenGroups = groups }
            } finish: {
                risenGroups = Self.maxGroups
            }
        }
    }

    /// docs/MOTION.md, Charts: bars grow from the baseline on first appear only,
    /// `appSmooth`, 30 ms apart, at most seven groups. Reduce Motion shows them grown.
    static let maxGroups = 7
    static let stagger: Duration = .milliseconds(30)

    /// The stagger group of the bar at `index`: consecutive bars share one, left to right.
    static func group(of index: Int, count: Int) -> Int {
        guard count > 0 else { return 0 }
        let groups = min(maxGroups, count)
        return min(groups - 1, index * groups / count)
    }

    private func hasRisen(_ index: Int) -> Bool {
        Self.isRisen(index: index, count: days.count, risenGroups: risenGroups, reduceMotion: reduceMotion)
    }

    /// Whether the bar at `index` of `count` shows its height yet. Read from the days
    /// on screen now, so a period that changes part-way splits into groups of its own.
    static func isRisen(index: Int, count: Int, risenGroups: Int?, reduceMotion: Bool) -> Bool {
        if reduceMotion { return true }
        guard let risenGroups else { return false }
        return group(of: index, count: count) < risenGroups
    }

    /// Steps through all seven groups whatever the day count (groups a short period
    /// doesn't use just pass), so a period change part-way can't leave groups that
    /// never rise or pop in. Cancelled (the page left), it stops where it got to and
    /// the next run carries on. With Reduce Motion, everything at once.
    static func rise(
        from risen: Int?,
        reduceMotion: Bool,
        pause: () async throws -> Void,
        show: (Int) -> Void,
        finish: () -> Void
    ) async {
        guard !reduceMotion else {
            finish()
            return
        }
        let start = risen ?? 0
        guard start < maxGroups else { return }
        for next in (start + 1)...maxGroups {
            if next > 1 {
                do { try await pause() } catch { return }
            }
            guard !Task.isCancelled else { return }
            show(next)
        }
    }

    /// Over-the-number days are amber; with Differentiate Without Color they're also striped.
    private func barFill(isOver: Bool) -> AnyShapeStyle {
        guard isOver else { return AnyShapeStyle(Palette.violet) }
        return ChartStyle.fill(color: Palette.care, pattern: withoutColor ? .diagonal : .solid, scheme: colorScheme)
    }

    private func money(_ minor: Int) -> String {
        Money(minorUnits: minor, currencyCode: currencyCode).formatted(locale: locale)
    }

    private func major(_ minor: Int) -> Double {
        let digits = CurrencyInfo.fractionDigits(for: currencyCode)
        var scale = 1.0
        for _ in 0..<digits { scale *= 10 }
        return Double(minor) / scale
    }
}

private struct DailyBarsChartDescriptor: AXChartDescriptorRepresentable {
    let days: [ChartsModel.DayTotal]
    let currencyCode: String
    let locale: Locale

    func makeChartDescriptor() -> AXChartDescriptor {
        let digits = CurrencyInfo.fractionDigits(for: currencyCode)
        var scale = 1.0
        for _ in 0..<digits { scale *= 10 }
        let labels = days.map { $0.day.formatted(.dateTime.month(.abbreviated).day().locale(locale)) }
        let maxMajor = days.map { Double($0.total) / scale }.max() ?? 0
        let xAxis = AXCategoricalDataAxisDescriptor(
            title: AppLanguage.localized("Day", locale: locale),
            categoryOrder: labels
        )
        let yAxis = AXNumericDataAxisDescriptor(
            title: AppLanguage.localized("Spent", locale: locale),
            range: 0...max(1, maxMajor),
            gridlinePositions: []
        ) { value in
            Money(major: Decimal(value), currencyCode: currencyCode).formatted(locale: locale)
        }
        let points = zip(labels, days).map { label, day in
            AXDataPoint(
                x: label,
                y: Double(day.total) / scale,
                label: Money(minorUnits: day.total, currencyCode: currencyCode).formatted(locale: locale)
            )
        }
        let series = AXDataSeriesDescriptor(
            name: AppLanguage.localized("Daily spending", locale: locale),
            isContinuous: false,
            dataPoints: points
        )
        return AXChartDescriptor(
            title: AppLanguage.localized("Daily spending", locale: locale),
            summary: nil,
            xAxis: xAxis,
            yAxis: yAxis,
            additionalAxes: [],
            series: [series]
        )
    }
}
