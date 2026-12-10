import SwiftUI

struct FinancialRecapsView: View {
    @Environment(MoneyStore.self) private var store
    @Environment(\.locale) private var locale
    @AppStorage("today.maskBalances") private var maskBalances = false
    @State private var weekly = true

    var body: some View {
        if maskBalances {
            MaskedFinanceView(title: "Financial recaps")
        } else {
            unmaskedContent
        }
    }

    @ViewBuilder
    private var unmaskedContent: some View {
        let calendar = store.calendar
        let end = calendar.date(byAdding: .day, value: 1, to: store.startOfToday) ?? store.now
        let start = calendar.date(byAdding: .day, value: weekly ? -7 : -30, to: end) ?? end
        let previousStart = calendar.date(byAdding: .day, value: weekly ? -7 : -30, to: start) ?? start
        let current = EverydayInsights.totals(store.payments, in: DateInterval(start: start, end: end), currency: store.currencyCode)
        let previous = EverydayInsights.totals(store.payments, in: DateInterval(start: previousStart, end: start), currency: store.currencyCode)
        let anomalies = store.spendingAnomalies
        List {
            Section {
                Picker("Period", selection: $weekly) {
                    Text("Last 7 days").tag(true)
                    Text("Last 30 days").tag(false)
                }
                .pickerStyle(.segmented)
            }
            Section {
                valueRow("Money out", current.out)
                valueRow("Money in", current.income)
                valueRow("Net cash flow", current.income.subtractingClamped(current.out))
            } header: { Text("Recorded activity") }
            Section {
                if current.unvalued > 0 || previous.unvalued > 0 {
                    Text("Comparison unavailable: some exchange rates are missing.")
                } else if store.earliestPaymentDate.map({ $0 <= previousStart }) != true {
                    Text("Not enough history for a comparison.")
                } else {
                    valueRow("Previous period spending", previous.out)
                    let difference = current.out.subtractingClamped(previous.out)
                    if difference > 0 { valueRow("Spending increased by", difference) }
                    else if difference < 0 { valueRow("Spending decreased by", 0.subtractingClamped(difference)) }
                    else { Text("Spending is unchanged.") }
                }
            } header: { Text("Compared with previous period") }
            if let top = current.categories.max(by: { $0.value < $1.value }) {
                Section {
                    HStack {
                        Text(store.categoryName(top.key, locale: locale))
                        Spacer()
                        Text(formatted(top.value)).monospacedDigit()
                    }
                } header: { Text("Top spending category") }
            }
            if !anomalies.isEmpty {
                Section {
                    ForEach(anomalies) { insight in
                        insightRow(insight)
                    }
                } header: { Text("Spending insights") }
            }
            TabBarPushedListClearance()
        }
        .tabBarIndicatorClearance()
        .listStyle(.insetGrouped)
        .softTopEdge()
        .nativeInteractivePop()
        .navigationTitle("Financial recaps")
    }

    private func formatted(_ units: Int) -> String {
        Money(minorUnits: units, currencyCode: store.currencyCode).formatted(locale: locale)
    }

    private func valueRow(_ label: LocalizedStringKey, _ units: Int) -> some View {
        ViewThatFits(in: .horizontal) {
            HStack { Text(label); Spacer(); Text(formatted(units)).monospacedDigit() }
            VStack(alignment: .leading) { Text(label); Text(formatted(units)).monospacedDigit() }
        }
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder
    private func insightRow(_ insight: SpendingAnomalyDetector.Insight) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Image.app(insight.systemImage)
                .foregroundStyle(insight.severity == .warning ? Palette.over : Palette.careText)
                .frame(width: 28, height: 28)
                .background(
                    (insight.severity == .warning ? Palette.over : Palette.care).opacity(0.14),
                    in: .rect(cornerRadius: Metrics.chipRadius)
                )
                .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 3) {
                Text(insightTitle(insight))
                    .font(.rowTitle)
                    .foregroundStyle(Palette.ink)
                Text(insightDetail(insight))
                    .font(.rowDetail)
                    .foregroundStyle(Palette.iron)
                    .readingLineHeight(Metrics.readingLineHeight)
            }
        }
        .padding(.vertical, 2)
        .accessibilityElement(children: .combine)
    }

    private func insightTitle(_ insight: SpendingAnomalyDetector.Insight) -> String {
        switch insight.kind {
        case .unsustainablePace:
            AppLanguage.localized("Spending pace is above plan", locale: locale)
        case .unusualExpense:
            if let cat = insight.category {
                AppLanguage.localized("Unusual \(store.categoryName(cat, locale: locale)) expense", locale: locale)
            } else {
                AppLanguage.localized("Unusual expense", locale: locale)
            }
        case .categorySpike:
            if let cat = insight.category {
                AppLanguage.localized("\(store.categoryName(cat, locale: locale)) spending spike", locale: locale)
            } else {
                AppLanguage.localized("Category spending spike", locale: locale)
            }
        case .categoryDrift:
            if let cat = insight.category {
                AppLanguage.localized("\(store.categoryName(cat, locale: locale)) trending up", locale: locale)
            } else {
                AppLanguage.localized("Category trending up", locale: locale)
            }
        }
    }

    private func insightDetail(_ insight: SpendingAnomalyDetector.Insight) -> String {
        switch insight.kind {
        case .unsustainablePace:
            let pace = formatted(insight.primaryAmount ?? 0)
            let days = insight.projectedShortfallDays ?? 1
            return AppLanguage.localized("Averaging \(pace)/day this cycle. At this pace, allowance may run short about ^[\(days) day](inflect: true) before payday.", locale: locale)
        case .unusualExpense:
            let amount = formatted(insight.primaryAmount ?? 0)
            let median = formatted(insight.baselineAmount ?? 0)
            return AppLanguage.localized("\(amount) is well above your typical \(median) in this category.", locale: locale)
        case .categorySpike:
            let pct = insight.percentChange ?? 0
            let current = formatted(insight.primaryAmount ?? 0)
            return AppLanguage.localized("Up \(pct)% over the last 30 days (\(current) total).", locale: locale)
        case .categoryDrift:
            let pct = insight.percentChange ?? 0
            return AppLanguage.localized("Increased for 3 consecutive 30-day periods (up \(pct)%).", locale: locale)
        }
    }
}
