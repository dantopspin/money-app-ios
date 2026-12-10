import SwiftUI

struct PlanCategoryLimitsView: View {
    @Environment(MoneyStore.self) private var store
    @Environment(\.locale) private var locale
    @AppStorage("today.maskBalances") private var masked = false
    @State private var category: SpendCategory?
    @State private var amount: Decimal?
    @State private var failed = false
    @State private var isSaving = false
    @FocusState private var limitFocused: Bool

    var body: some View {
        if masked {
            MaskedFinanceView(title: "Category limits")
        } else {
            List {
                if store.plan.categoryLimits.isEmpty {
                    Section {
                        AppEmptyState(title: "No category limits yet", description: "Choose a category below to set a spending limit.", symbol: "chart.pie")
                    }
                    .listRowBackground(Color.clear)
                }
                Section {
                    ForEach(store.categories(isIncome: false)) { item in
                        Button {
                            category = item
                            amount = Money(minorUnits: store.plan.categoryLimits[item] ?? 0, currencyCode: store.currencyCode).decimalValue
                        } label: {
                            if let limit = store.plan.categoryLimits[item] {
                                CategoryLimitRow(row: CategoryLimit(category: item, limit: limit, spent: store.spent(on: item), currencyCode: store.currencyCode))
                            } else {
                                Label { Text(store.categoryName(item, locale: locale)) } icon: { Image.app(store.categorySymbol(item)) }
                                    .frame(minHeight: Metrics.minTapTarget)
                            }
                        }
                        .buttonStyle(.plain)
                        .disabled(store.isWriteBlocked)
                    }
                }
                TabBarPushedListClearance()
            }
            .tabBarIndicatorClearance()
            .listStyle(.insetGrouped)
            .softTopEdge()
            .nativeInteractivePop()
            .navigationTitle("Category limits")
            .sheet(item: $category) { item in
                FinanceRevealGate {
                    NavigationStack {
                        Form {
                            TextField("Category limit", value: $amount, format: .number)
                                .keyboardType(CurrencyKeyboard.type(for: store.currencyCode))
                                .focused($limitFocused)
                            Text("Set zero to remove the limit.").font(.rowDetail)
                        }
                        .navigationTitle(store.categoryName(item, locale: locale))
                        .keyboardDoneButton { limitFocused = false }
                        .toolbar {
                            ToolbarItem(placement: .cancellationAction) { Button("Cancel") { category = nil } }
                            ToolbarItem(placement: .confirmationAction) {
                                ConfirmToolbarButton("Save") {
                                    guard !isSaving, let value = validAmount else { return }
                                    isSaving = true
                                    if store.saveHubCategoryLimit(item, amount: value.minorUnits) {
                                        isSaving = false
                                        category = nil
                                    } else {
                                        isSaving = false
                                        failed = true
                                    }
                                }
                                .disabled(validAmount == nil || store.isWriteBlocked || isSaving)
                            }
                        }
                        .alert("Couldn't save", isPresented: $failed) { Button("OK", role: .cancel) {} }
                    }
                }
            }
        }
    }

    private var validAmount: Money? {
        guard let amount, amount >= 0 else { return nil }
        return Money.checked(major: amount, currencyCode: store.currencyCode)
    }
}
