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

    private var unmaskedContent: some View {
        let calendar = store.calendar
        let end = calendar.date(byAdding: .day, value: 1, to: store.startOfToday) ?? store.now
        let start = calendar.date(byAdding: .day, value: weekly ? -7 : -30, to: end) ?? end
        let previousStart = calendar.date(byAdding: .day, value: weekly ? -7 : -30, to: start) ?? start
        let current = EverydayInsights.totals(store.payments, in: DateInterval(start: start, end: end), currency: store.currencyCode)
        let previous = EverydayInsights.totals(store.payments, in: DateInterval(start: previousStart, end: start), currency: store.currencyCode)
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
                        Text(store.categoryName(top.key))
                        Spacer()
                        Text(formatted(top.value)).monospacedDigit()
                    }
                } header: { Text("Top spending category") }
            }
            TabBarPushedListClearance()
        }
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
}
