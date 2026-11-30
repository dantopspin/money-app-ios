import SwiftUI

/// A simple form for one repeating bill.
struct AddBillSheet: View {
    @Environment(MoneyStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var amount: Decimal?
    @State private var dueDate = Date.now
    @State private var repeats: Bill.Repeat = .monthly

    @FocusState private var isNameFocused: Bool
    @FocusState private var isAmountFocused: Bool

    var body: some View {
        NavigationStack {
            Form {
                TextField("Name, like Rent", text: $name)
                    .focused($isNameFocused)
                    .textInputAutocapitalization(.words)
                TextField("Amount", value: $amount, format: .number)
                    .keyboardType(.decimalPad)
                    .focused($isAmountFocused)
                DatePicker("Next due", selection: $dueDate, displayedComponents: .date)
                Picker("Repeats", selection: $repeats) {
                    Text("Every week").tag(Bill.Repeat.weekly)
                    Text("Every 2 weeks").tag(Bill.Repeat.everyTwoWeeks)
                    Text("Every month").tag(Bill.Repeat.monthly)
                    Text("Every 3 months").tag(Bill.Repeat.everyThreeMonths)
                    Text("Every year").tag(Bill.Repeat.yearly)
                }
            }
            .navigationTitle("New bill")
            .keyboardDoneButton { isNameFocused = false; isAmountFocused = false }
            .toolbarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel", role: .cancel) { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save bill", action: save)
                        .buttonStyle(.glassProminent)
                        .disabled(!canSave)
                }
            }
        }
        .presentationDetents([.medium, .large])
    }

    private var canSave: Bool {
        !name.trimmingCharacters(in: .whitespaces).isEmpty && (amount ?? 0) > 0
    }

    private func save() {
        guard let amount else { return }
        let bill = Bill(
            name: name.trimmingCharacters(in: .whitespaces),
            amount: Money(major: amount, currencyCode: store.currencyCode),
            dueDate: dueDate,
            repeats: repeats
        )
        store.addBill(bill)
        dismiss()
    }
}
