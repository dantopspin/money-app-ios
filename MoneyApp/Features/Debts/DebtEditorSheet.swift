import SwiftUI

struct DebtEditorSheet: View {
    @Environment(MoneyStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var draft: DebtDraft
    @FocusState private var isPersonFocused: Bool

    init(draft: DebtDraft) {
        _draft = State(initialValue: draft)
    }

    @FocusState private var isAmountFocused: Bool
    @FocusState private var isNoteFocused: Bool
    @State private var isSaving = false

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Picker("Who owes", selection: $draft.direction) {
                        ForEach(Debt.Direction.allCases) { option in
                            Text(option.title).tag(option)
                        }
                    }
                    .pickerStyle(.segmented)
                    .listRowBackground(Color.clear)
                    .listRowInsets(EdgeInsets())
                }

                Section {
                    TextField("Name", text: $draft.person)
                        .limitLength($draft.person, to: TextLimit.name)
                        .textContentType(.name)
                        .focused($isPersonFocused)
                        .submitLabel(.done)
                    TextField("Amount", value: $draft.amount, format: .number)
                        .keyboardType(CurrencyKeyboard.type(for: draft.currencyCode))
                        .id("debt-amount-\(draft.currencyCode)")
                        .focused($isAmountFocused)
                    CurrencyPicker(currencyCode: $draft.currencyCode)
                        .onChange(of: draft.currencyCode) { old, new in
                            guard old != new else { return }
                            draft.amount = nil
                        }
                    TextField("What for (optional)", text: $draft.note)
                        .limitLength($draft.note, to: TextLimit.note)
                        .focused($isNoteFocused)
                        .submitLabel(.done)
                }

                Section {
                    Toggle("Due date", isOn: $draft.hasDueDate.animation(.appSnappy))
                    if draft.hasDueDate {
                        DatePicker("Pay back by", selection: $draft.dueDate, displayedComponents: .date)
                    }
                } footer: {
                    Text("Lending and borrowing are never money in or out, so this doesn't change your daily number.")
                }
            }
            .koppiScrollSurface(.modalForm())
            .navigationTitle(draft.isNew ? "New debt" : "Edit debt")
            .keyboardDoneButton { isPersonFocused = false; isAmountFocused = false; isNoteFocused = false }
            .toolbarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel", role: .cancel) { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    ConfirmToolbarButton("Save", action: save)
                        .disabled(!draft.canSave || store.isWriteBlocked || isSaving)
                }
            }
        }
        .presentationDetents([.medium, .large])
    }

    private func save() {
        guard !isSaving, let debt = draft.makeDebt() else { return }
        isSaving = true
        store.upsertDebt(debt)
        dismiss()
    }
}
