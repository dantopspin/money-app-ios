import SwiftUI

struct MerchantRulesView: View {
    @Environment(MoneyStore.self) private var store
    @Environment(\.locale) private var locale
    @State private var draft: MerchantRule?
    @State private var failed = false

    var body: some View {
        List {
            Section {
                ForEach(store.merchantRules) { rule in
                    Button { draft = rule } label: {
                        VStack(alignment: .leading, spacing: Metrics.rowTextSpacing) {
                            Text(rule.merchant).font(.rowTitle)
                            Text(store.categoryName(rule.category, locale: locale)).font(.rowDetail).foregroundStyle(Palette.iron)
                        }
                        .frame(minHeight: Metrics.minTapTarget)
                    }
                    .disabled(store.isWriteBlocked || store.sharing.isActive)
                    .swipeActions {
                        Button(role: .destructive) {
                            failed = !store.removeMerchantRule(rule.id)
                        } label: { Label { Text("Delete") } icon: { Image.app("trash") } }
                        .disabled(store.isWriteBlocked || store.sharing.isActive)
                    }
                }
                Button {
                    draft = MerchantRule(merchant: "", kind: .moneyOut, category: .groceries)
                } label: {
                    Label { Text("Add rule") } icon: { Image.app("plus") }
                        .frame(minHeight: Metrics.minTapTarget)
                }
                .disabled(store.isWriteBlocked || store.sharing.isActive)
            } footer: {
                Text("Rules suggest a category when a new payment has the same note. Your manual choice always wins.")
            }
        }
        .listStyle(.insetGrouped)
        .koppiScrollSurface(.detailList)
        .navigationTitle("Transaction rules")
        .sheet(item: $draft) { rule in MerchantRuleEditor(rule: rule) }
        .alert("Couldn't save", isPresented: $failed) { Button("OK", role: .cancel) {} }
    }
}

private struct MerchantRuleEditor: View {
    @Environment(MoneyStore.self) private var store
    @Environment(\.locale) private var locale
    @Environment(\.dismiss) private var dismiss
    @State var rule: MerchantRule
    @State private var failed = false

    var body: some View {
        NavigationStack {
            Form {
                TextField("Merchant or note", text: $rule.merchant)
                    .limitLength($rule.merchant, to: TextLimit.note)
                Picker("Type", selection: $rule.kind) {
                    Text("Money out").tag(Payment.Kind.moneyOut)
                    Text("Money in").tag(Payment.Kind.moneyIn)
                }
                .onChange(of: rule.kind) {
                    rule.category = rule.kind == .moneyIn ? .income : .groceries
                }
                Picker("Category", selection: $rule.category) {
                    ForEach(store.categories(isIncome: rule.kind == .moneyIn)) { category in
                        Text(store.categoryName(category, locale: locale)).tag(category)
                    }
                }
            }
            .koppiScrollSurface(.modalForm())
            .navigationTitle("Transaction rules")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        if store.saveMerchantRule(rule) { dismiss() } else { failed = true }
                    }
                    .disabled(MerchantRule.normalized(rule.merchant).isEmpty)
                }
            }
            .alert("Couldn't save", isPresented: $failed) { Button("OK", role: .cancel) {} }
        }
    }
}
