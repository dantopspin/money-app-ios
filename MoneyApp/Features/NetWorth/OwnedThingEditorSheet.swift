import SwiftUI

struct OwnedThingEditorSheet: View {
    @Environment(MoneyStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var draft: OwnedThingDraft
    @FocusState private var isNameFocused: Bool

    init(draft: OwnedThingDraft) {
        _draft = State(initialValue: draft)
    }

    @FocusState private var isValueFocused: Bool

    var body: some View {
        NavigationStack {
            Form {
                TextField("Name, like Savings pot or Car", text: $draft.name)
                    .limitLength($draft.name, to: TextLimit.name)
                    .focused($isNameFocused)
                    .textInputAutocapitalization(.sentences)
                TextField("What it's worth", value: $draft.value, format: .number)
                    .keyboardType(.decimalPad)
                    .focused($isValueFocused)
                CurrencyPicker(currencyCode: $draft.currencyCode)
            }
            .navigationTitle(draft.isNew ? "Something you own" : "Edit")
            .keyboardDoneButton { isNameFocused = false; isValueFocused = false }
            .toolbarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel", role: .cancel) { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save", role: .confirm, action: save)
                        .disabled(!draft.canSave)
                }
            }
            .task {
                if draft.isNew { isNameFocused = true }
            }
        }
        .presentationDetents([.medium, .large])
    }

    private func save() {
        guard let thing = draft.makeThing() else { return }
        store.upsertThing(thing)
        dismiss()
    }
}
