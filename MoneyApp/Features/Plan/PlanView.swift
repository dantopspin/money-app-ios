import SwiftUI

/// Spending plan, limits, bills and the payday forecast.
struct PlanView: View {
    @Environment(MoneyStore.self) private var store
    @Environment(\.locale) private var locale
    /// The one sheet Plan shows, if any.
    @State private var sheet: PlanSheet?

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
                            Button("Add a bill") { sheet = .addBill }
                        }
                    } else {
                        ForEach(store.billsThisPeriod) { bill in
                            PlanBillRow(bill: bill)
                        }
                        Button("Add a bill", systemImage: "plus") { sheet = .addBill }
                    }
                } header: {
                    Text("Bills before payday")
                }

                Section {
                    ForecastRow(forecast: store.forecast, currencyCode: store.currencyCode)
                }

                Section("More") {
                    Button {
                        sheet = .share
                    } label: {
                        LabeledContent {
                            Text(store.sharing.isActive ? String(localized: "Shared") : String(localized: "Just you"))
                        } label: {
                            Label(store.sharing.isActive ? "Shared plan" : "Spend together", systemImage: "person.2.circle")
                        }
                    }
                    .tint(Palette.ink)
                    NavigationLink(value: PlanDestination.netWorth) {
                        LabeledContent {
                            Text(Money(minorUnits: store.netWorth.total, currencyCode: store.currencyCode).formatted(locale: locale))
                        } label: {
                            Label("Your total", systemImage: "sum")
                        }
                    }
                    NavigationLink(value: PlanDestination.debts) {
                        LabeledContent {
                            Text(debtSummary)
                        } label: {
                            Label { Text("Debts") } icon: { Image.app("person.2") }
                        }
                    }
                    LabeledContent {
                        Text("Coming in 1.2")
                    } label: {
                        Label { Text("Goals") } icon: { Image.app("star") }
                    }
                    .foregroundStyle(Palette.iron)
                }
            }
            .listStyle(.insetGrouped)
            .softTopEdge()
            .navigationTitle("Plan")
            .navigationDestination(for: PlanDestination.self) { destination in
                switch destination {
                case .debts: DebtsView()
                case .netWorth: NetWorthView()
                }
            }
            .sheet(item: $sheet) { sheet in
                switch sheet {
                case .share: SharePlanSheet()
                case .addBill: AddBillSheet()
                }
            }
        }
    }

    /// "£40 owed to you · £25 you owe", or "None" when there are no open debts.
    private var debtSummary: String {
        let owed = store.openDebtsTotal(.owedToMe)
        let owe = store.openDebtsTotal(.iOwe)
        var parts: [String] = []
        if owed.minorUnits > 0 { parts.append(String(localized: "+\(owed.formatted(locale: locale, showsFraction: false))")) }
        if owe.minorUnits > 0 { parts.append(String(localized: "−\(owe.formatted(locale: locale, showsFraction: false))")) }
        return parts.isEmpty ? String(localized: "None") : parts.joined(separator: " · ")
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

private enum PlanSheet: Identifiable {
    case addBill, share

    var id: Self { self }
}
