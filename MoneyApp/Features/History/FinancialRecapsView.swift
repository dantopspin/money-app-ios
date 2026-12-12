import SwiftUI

struct FinancialRecapsView: View {
    @Environment(MoneyStore.self) private var store
    @Environment(\.locale) private var locale
    @AppStorage("today.maskBalances") private var maskBalances = false
    @State private var weekly = true
    @Environment(PurchaseManager.self) private var purchases
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @AppStorage("recap.hideProTip") private var hideProTip = false
    @AppStorage("recap.pauseProUntil") private var pauseProUntil = 0.0
    @State private var showReceipt = false
    @State private var showAutomation = false

    var body: some View {
        if maskBalances {
            MaskedFinanceView(title: "Financial recaps")
        } else {
            unmaskedContent
        }
    }

    @ViewBuilder
    private var unmaskedContent: some View {
        let recap = store.financialRecapTotals(weekly: weekly)
        let current = recap.current
        let previous = recap.previous
        let previousStart = recap.previousStart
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
                if current.unvalued > 0 {
                    Text("Totals exclude payments with missing exchange rates.")
                        .foregroundStyle(Palette.careText)
                }
                valueRow("Money out", current.out)
                valueRow("Money in", current.income)
                valueRow("Net cash flow", current.income.subtractingClamped(current.out))
                if current.unvalued == 0 {
                    valueRow("Daily average including bills", AllowanceCalculator.divideRounded(current.out, by: weekly ? 7 : 30))
                }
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
            if current.unvalued == 0, let topCategory = recap.topCategory {
                Section {
                    HStack {
                        Text(store.categoryName(topCategory, locale: locale))
                        Spacer()
                        Text(formatted(recap.topCategoryTotal)).monospacedDigit()
                    }
                } header: { Text("Top spending category") }
            }
            personalInsights(recap)
            if !anomalies.isEmpty {
                Section {
                    ForEach(anomalies) { insight in
                        insightRow(insight)
                    }
                } header: { Text("Spending insights") }
            }
            if !purchases.isPro, !hideProTip, !store.isWriteBlocked, !store.sharing.isActive,
               store.plan.contains(store.now), store.checkItems.isEmpty, !store.allowance.isEstimate,
               !store.allowance.isOver, let tip = EverydayInsights.ProTip.suggestion(
                   for: current, forecast: store.forecast, now: store.now,
                   hidden: hideProTip, pausedUntil: pauseProUntil
               ) {
                proSuggestion(tip)
            }
            TabBarPushedListClearance()
        }
        .koppiScrollSurface(.collectionList)
        .listStyle(.insetGrouped)
        .nativeInteractivePop()
        .navigationTitle("Financial recaps")
        .sheet(isPresented: $showReceipt, onDismiss: pauseTips) {
            FinanceRevealGate { SnapReceiptSheet { showReceipt = false } }
        }
        .sheet(isPresented: $showAutomation, onDismiss: pauseTips) {
            FinanceRevealGate {
                NavigationStack {
                    ShortcutsSetupGuide()
                        .toolbar {
                            ToolbarItem(placement: .cancellationAction) {
                                Button("Done") { showAutomation = false }
                            }
                        }
                }
            }
        }
    }

    private func pauseTips() {
        guard !purchases.isPro else { return }
        pauseProUntil = EverydayInsights.ProTip.pauseEnd(from: store.now, calendar: store.calendar)
    }

    private func proSuggestion(_ tip: EverydayInsights.ProTip) -> some View {
        Section {
            switch tip {
            case .receipts(let count):
                Text("Grocery payments without a receipt: \(count)")
                Text("With Pro, photograph a receipt and check the amount and merchant before saving.")
                    .font(.rowDetail)
                    .foregroundStyle(Palette.iron)
                Button("View Pro plans for receipt scanning") { showReceipt = true }
            case .shortcuts(let count):
                Text("Everyday payments without a receipt: \(count)")
                Text("Use Apple Pay? With Pro, set up a personal automation in Shortcuts and review supported payments in Koppi.")
                    .font(.rowDetail)
                    .foregroundStyle(Palette.iron)
                Button("View Pro plans for Apple Pay capture") { showAutomation = true }
            }
            Menu("Suggestion preferences") {
                Button("Pause for 14 days", action: pauseTips)
                Button("Hide Pro tips in recaps") { hideProTip = true }
            }
        } header: { Text("Spend less time logging") }
    }

    @ViewBuilder private func personalInsights(_ recap: FinancialRecapTotalsModel) -> some View {
        let current = recap.current
        if current.unvalued == 0 {
            if store.earliestPaymentDate.map({ $0 <= recap.previousStart }) == true,
               let reduction = EverydayInsights.reduction(current: current, previous: recap.previous) {
                Section {
                    let category = store.categoryName(reduction.category, locale: locale)
                    Text("You spent \(formatted(reduction.difference)) less on \(category) (\(reduction.percent)% lower).")
                } header: { Text("Compared with previous period") }
            }
            if !weekly, let pattern = recap.pattern,
               let start = store.calendar.date(byAdding: .day, value: 30, to: recap.previousStart),
               store.earliestPaymentDate.map({ $0 <= start }) == true {
                Section {
                    valueRow("Weekend daily average", pattern.weekend)
                    valueRow("Weekday daily average", pattern.weekday)
                } footer: {
                    Text("Last 30 days, including days with no spending. Bill payments are excluded.")
                }
            }
            if !weekly, current.recordedPay > 0, current.paidBills > 0 {
                Section {
                    valueRow("Recorded pay", current.recordedPay)
                    valueRow("Bills paid", current.paidBills)
                } footer: {
                    let ratio = Double(current.paidBills) / Double(current.recordedPay)
                    let share = ratio.formatted(.percent.precision(.fractionLength(0...1)).locale(locale))
                    Text("Bills paid were \(share) of recorded pay. Gifts and refunds are excluded.")
                }
            }
        }
    }

    private func formatted(_ units: Int) -> String {
        Money(minorUnits: units, currencyCode: store.currencyCode).formatted(locale: locale)
    }

    private func valueRow(_ label: LocalizedStringKey, _ units: Int) -> some View {
        ViewThatFits(in: .horizontal) {
            HStack { Text(label); Spacer(); Text(formatted(units)).monospacedDigit() }
            VStack(alignment: .leading) { Text(label); Text(formatted(units)).monospacedDigit() }
        }
        .contentTransition(reduceMotion ? .opacity : .numericText())
        .animation(reduceMotion ? nil : .appSmooth, value: units)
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
