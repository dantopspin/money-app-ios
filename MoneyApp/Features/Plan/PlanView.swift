import SwiftUI

/// Spending plan, limits, bills and the payday forecast.
struct PlanView: View {
    @Environment(MoneyStore.self) private var store
    @State private var isAddBillPresented = false

    var body: some View {
        NavigationStack {
            List {
                Section {
                    PlanSummary(
                        limit: store.plan.limit,
                        spent: Money(minorUnits: store.spentThisPeriod, currencyCode: store.currencyCode),
                        forecast: store.forecast
                    )
                }

                if !store.plan.categoryLimits.isEmpty {
                    Section("What for limits") {
                        ForEach(limitRows) { row in
                            CategoryLimitRow(row: row)
                        }
                    }
                }

                Section {
                    if store.billsThisPeriod.isEmpty {
                        ContentUnavailableView {
                            Label("No bills yet", systemImage: "doc.text")
                        } description: {
                            Text("Add rent, phone and the rest so they're counted before they happen.")
                        } actions: {
                            Button("Add a bill") { isAddBillPresented = true }
                        }
                    } else {
                        ForEach(store.billsThisPeriod) { bill in
                            PlanBillRow(bill: bill)
                        }
                        Button("Add a bill", systemImage: "plus") { isAddBillPresented = true }
                    }
                } header: {
                    Text("Bills before payday")
                }

                Section {
                    ForecastRow(forecast: store.forecast, currencyCode: store.currencyCode)
                }

                Section("More") {
                    LabeledContent("Goals", value: "Coming in 1.2")
                    LabeledContent("Money I owe", value: "Coming in 1.2")
                    LabeledContent("Your total", value: "Coming in 1.2")
                }
                .foregroundStyle(.secondary)
            }
            .listStyle(.insetGrouped)
            .navigationTitle("Plan")
            .sheet(isPresented: $isAddBillPresented) {
                AddBillSheet()
            }
        }
    }

    private var limitRows: [CategoryLimit] {
        store.plan.categoryLimits
            .map { CategoryLimit(category: $0.key, limit: $0.value, spent: store.spent(on: $0.key), currencyCode: store.currencyCode) }
            .sorted { $0.fraction > $1.fraction }
    }
}

#Preview {
    PlanView()
        .environment(MoneyStore.sample())
}
