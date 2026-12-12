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
    @State private var isSaving = false

    var body: some View {
        NavigationStack {
            Form {
                TextField("Name, like Savings pot or Car", text: $draft.name)
                    .limitLength($draft.name, to: TextLimit.name)
                    .focused($isNameFocused)
                    .textInputAutocapitalization(.sentences)
                    .submitLabel(.done)
                TextField("What it's worth", value: $draft.value, format: .number)
                    .keyboardType(CurrencyKeyboard.type(for: draft.currencyCode))
                    .id("thing-value-\(draft.currencyCode)")
                    .focused($isValueFocused)
                CurrencyPicker(currencyCode: $draft.currencyCode)
                    .onChange(of: draft.currencyCode) { old, new in
                        guard old != new else { return }
                        draft.value = nil
                    }
            }
            .koppiScrollSurface(.modalForm())
            .navigationTitle(draft.isNew ? "Something you own" : "Edit")
            .keyboardDoneButton { isNameFocused = false; isValueFocused = false }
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
        guard !isSaving, let thing = draft.makeThing() else { return }
        isSaving = true
        store.upsertThing(thing)
        dismiss()
    }
}
