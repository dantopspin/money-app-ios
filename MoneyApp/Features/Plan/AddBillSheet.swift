import SwiftUI

/// A simple form for one repeating bill.
struct AddBillSheet: View {
    @Environment(MoneyStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var amount: Decimal?
    @State private var billCurrency: String
    @State private var dueDate = Date.now
    @State private var repeats: Bill.Repeat = .monthly
    @State private var category: SpendCategory = .bills

    private let editing: Bill?
    private let suggestion: RecurringSuggestions.Candidate?
    @State private var isSubscription: Bool
    @State private var errorShown = false
    @State private var stopConfirmation = false

    /// `nextDue` is where the edited schedule picks up: `MoneyStore.nextEditableDue`.
    init(editing: Bill? = nil, nextDue: Date? = nil, subscription: Bool = false, suggestion: RecurringSuggestions.Candidate? = nil) {
        self.editing = editing
        self.suggestion = suggestion
        _isSubscription = State(initialValue: editing?.isSubscription ?? subscription)
        _name = State(initialValue: editing?.name ?? suggestion?.name ?? "")
        _amount = State(initialValue: editing?.amount.decimalValue ?? suggestion?.amount.decimalValue)
        _billCurrency = State(initialValue: editing?.amount.currencyCode ?? suggestion?.amount.currencyCode ?? "")
        _dueDate = State(initialValue: max(nextDue ?? editing?.dueDate ?? suggestion?.nextDue ?? .now, Calendar.current.startOfDay(for: .now)))
        _repeats = State(initialValue: editing?.repeats ?? suggestion?.repeats ?? .monthly)
        _category = State(initialValue: editing?.category ?? suggestion?.category ?? .bills)
    }

    @FocusState private var isNameFocused: Bool
    @FocusState private var isAmountFocused: Bool

    var body: some View {
        NavigationStack {
            Form {
                TextField(isSubscription ? LocalizedStringKey("Subscription name") : LocalizedStringKey("Name, like Rent"), text: $name)
                    .limitLength($name, to: TextLimit.name)
                    .focused($isNameFocused)
                    .textInputAutocapitalization(.words)
                TextField("Amount", value: $amount, format: .number)
                    .keyboardType(.decimalPad)
                    .focused($isAmountFocused)
                CurrencyPicker(currencyCode: $billCurrency)
                Picker("What for", selection: $category) {
                    ForEach(store.categories(isIncome: false)) { value in
                        Label { Text(store.categoryName(value)) } icon: { Image.app(store.categorySymbol(value)) }
                            .tag(value)
                    }
                }
                .frame(minHeight: Metrics.minTapTarget)
                DatePicker("Next due", selection: $dueDate, in: Calendar.current.startOfDay(for: .now)..., displayedComponents: .date)
                Toggle("Subscription", isOn: $isSubscription)
                Picker("Repeats", selection: $repeats) {
                    Text("Every week").tag(Bill.Repeat.weekly)
                    Text("Every 2 weeks").tag(Bill.Repeat.everyTwoWeeks)
                    Text("Every month").tag(Bill.Repeat.monthly)
                    Text("Every 3 months").tag(Bill.Repeat.everyThreeMonths)
                    Text("Every year").tag(Bill.Repeat.yearly)
                }
                if let editing, editing.seriesClosed != true {
                    Section {
                        Button(isSubscription ? LocalizedStringKey("Stop tracking subscription") : LocalizedStringKey("Stop future bills"), role: .destructive) { stopConfirmation = true }
                    } footer: {
                        Text("Paid and overdue bills will be kept.")
                    }
                    .confirmationDialog(isSubscription ? LocalizedStringKey("Stop tracking subscription?") : LocalizedStringKey("Stop future bills?"), isPresented: $stopConfirmation, titleVisibility: .visible) {
                        Button(isSubscription ? LocalizedStringKey("Stop tracking subscription") : LocalizedStringKey("Stop future bills"), role: .destructive) {
                            if store.stopBillSeries(editing) { dismiss() } else { errorShown = true }
                        }
                    } message: {
                        if isSubscription {
                            Text("This stops tracking in Koppi only. It does not cancel your subscription with the provider. Paid and overdue bills will be kept.")
                        } else {
                            Text("Future unpaid bills will be removed. Paid and overdue bills will be kept.")
                        }
                    }
                }
            }
            .onAppear { if billCurrency.isEmpty { billCurrency = store.currencyCode } }
            .navigationTitle(isSubscription ? (editing == nil ? LocalizedStringKey("New subscription") : LocalizedStringKey("Edit subscription")) : (editing == nil ? LocalizedStringKey("New bill") : LocalizedStringKey("Edit future bills")))
            .keyboardDoneButton { isNameFocused = false; isAmountFocused = false }
            .toolbarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel", role: .cancel) { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(isSubscription ? LocalizedStringKey("Save subscription") : LocalizedStringKey("Save bill"), role: .confirm, action: save)
                        .disabled(!canSave)
                }
            }
        }
        .alert("Couldn't save bill", isPresented: $errorShown) { Button("OK", role: .cancel) {} }
        .presentationDetents([.medium, .large])
    }

    private var canSave: Bool {
        guard !name.trimmingCharacters(in: .whitespaces).isEmpty,
              let amount,
              let money = Money.checked(major: amount, currencyCode: billCurrency.isEmpty ? store.currencyCode : billCurrency)
        else { return false }
        return money.minorUnits > 0
    }

    private func save() {
        guard let amount, let money = Money.checked(major: amount, currencyCode: billCurrency.isEmpty ? store.currencyCode : billCurrency), money.minorUnits > 0 else { errorShown = true; return }
        let bill = Bill(
            name: name.trimmingCharacters(in: .whitespaces),
            amount: money,
            dueDate: dueDate,
            repeats: repeats,
            systemImage: store.categorySymbol(category),
            category: category,
            isSubscription: isSubscription
        )
        if let editing {
            guard store.replaceBillSeries(editing, with: bill) else { errorShown = true; return }
        } else {
            if let suggestion, !RecurringSuggestions.candidates(payments: store.payments, bills: store.bills, today: store.startOfToday, calendar: store.calendar).contains(where: { $0.id == suggestion.id }) {
                errorShown = true; return
            }
            guard store.addBill(bill) else { errorShown = true; return }
        }
        dismiss()
    }
}
