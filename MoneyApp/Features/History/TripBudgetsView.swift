import SwiftUI

struct TripBudgetsView: View {
    @Environment(MoneyStore.self) private var store
    @Environment(\.locale) private var locale
    @AppStorage("today.maskBalances") private var masked = false
    @State private var draft: TripBudget?
    @State private var failed = false

    var body: some View {
        List {
            Section {
                ForEach(store.tripBudgets) { group in
                    Button { draft = group } label: {
                        let currency = group.limit?.currencyCode ?? store.currencyCode
                        let summary = group.summary(payments: store.payments, currency: currency)
                        VStack(alignment: .leading, spacing: Metrics.rowTextSpacing) {
                            Text(group.name).font(.rowTitle)
                            Text(masked ? "••••••" : Money(minorUnits: summary.spent, currencyCode: currency).formatted(locale: locale))
                                .font(.rowValue)
                                .accessibilityLabel(masked ? Text("Hidden") : Text(Money(minorUnits: summary.spent, currencyCode: currency).formatted(locale: locale)))
                            if let limit = group.limit, !masked, summary.unvalued == 0 {
                                let left = limit.minorUnits.subtractingClamped(summary.spent)
                                Text(left >= 0 ? AppLanguage.localized("Remaining", locale: locale) : AppLanguage.localized("Over budget", locale: locale))
                                    .font(.rowDetail)
                                Text(Money(minorUnits: left, currencyCode: currency).magnitude.formatted(locale: locale))
                                    .font(.rowDetail)
                            }
                            if summary.unvalued > 0 {
                                Text("Incomplete totals").font(.rowDetail)
                            }
                        }
                        .frame(minHeight: Metrics.minTapTarget)
                    }
                    .disabled(store.isWriteBlocked || store.sharing.isActive || masked)
                    .swipeActions {
                        Button(role: .destructive) {
                            failed = !store.removeTripBudget(group.id)
                        } label: { Label { Text("Delete") } icon: { Image.app("trash") } }
                        .disabled(store.isWriteBlocked || store.sharing.isActive || masked)
                    }
                }
                Button { draft = TripBudget(name: "", limit: nil) } label: {
                    Label { Text("Add tag or trip") } icon: { Image.app("plus") }
                        .frame(minHeight: Metrics.minTapTarget)
                }
                .disabled(store.isWriteBlocked || store.sharing.isActive || masked)
            } footer: {
                Text("Group existing expenses without moving money or changing your daily allowance. A payment can belong to several groups.")
            }
            TabBarPushedListClearance()
        }
        .tabBarIndicatorClearance()
        .listStyle(.insetGrouped)
        .softTopEdge()
        .nativeInteractivePop()
        .navigationTitle("Tags & trip budgets")
        .sheet(item: $draft) { group in TripBudgetEditor(group: group) }
        .alert("Couldn't save", isPresented: $failed) { Button("OK", role: .cancel) {} }
    }
}

private struct TripBudgetEditor: View {
    @Environment(MoneyStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @Environment(\.locale) private var locale
    @State private var group: TripBudget
    @State private var limit: Decimal?
    @State private var query = ""
    @State private var indexedExpenses: [(payment: Payment, foldedNote: String)] = []
    @State private var failed = false

    init(group: TripBudget) {
        _group = State(initialValue: group)
        _limit = State(initialValue: group.limit?.decimalValue)
    }

    var body: some View {
        let currency = group.limit?.currencyCode ?? store.currencyCode
        NavigationStack {
            Form {
                Section {
                    TextField("Name", text: $group.name)
                        .limitLength($group.name, to: TextLimit.name)
                    TextField("Optional spending limit", value: $limit, format: .number)
                        .keyboardType(.decimalPad)
                    Text(currency).font(.rowDetail)
                }
                Section {
                    TextField("Search payments", text: $query)
                    ForEach(filteredExpenses) { payment in
                        Button {
                            if group.paymentIDs.contains(payment.id) { group.paymentIDs.remove(payment.id) }
                            else { group.paymentIDs.insert(payment.id) }
                        } label: {
                            HStack {
                                Image.app(group.paymentIDs.contains(payment.id) ? "checkmark.circle.fill" : "circle")
                                    .accessibilityHidden(true)
                                PaymentRow(payment: payment)
                            }
                        }
                        .accessibilityAddTraits(group.paymentIDs.contains(payment.id) ? .isSelected : [])
                    }
                } header: { Text("Choose expenses") }
            }
            .onAppear(perform: rebuildExpenseIndex)
            .onChange(of: store.revision) { _, _ in rebuildExpenseIndex() }
            .navigationTitle("Tags & trip budgets")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        var value = group
                        if let limit {
                            guard let money = Money.checked(major: limit, currencyCode: currency), money.minorUnits > 0 else { failed = true; return }
                            value.limit = money
                        } else { value.limit = nil }
                        if store.saveTripBudget(value) { dismiss() } else { failed = true }
                    }
                }
            }
            .alert("Couldn't save", isPresented: $failed) { Button("OK", role: .cancel) {} }
        }
    }

    private var filteredExpenses: [Payment] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return indexedExpenses.map(\.payment) }
        let foldedQuery = trimmed.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: .current)
        return indexedExpenses.compactMap { $0.foldedNote.contains(foldedQuery) ? $0.payment : nil }
    }

    private func rebuildExpenseIndex() {
        indexedExpenses = store.payments.compactMap { payment in
            guard payment.isSpending, payment.addedBy == nil else { return nil }
            let folded = payment.note.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: .current)
            return (payment, folded)
        }
    }
}
