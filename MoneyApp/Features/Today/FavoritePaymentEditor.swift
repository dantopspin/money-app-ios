import SwiftUI

struct FavoritePaymentEditor: View {
    @Environment(MoneyStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var note: String
    @State private var amount: Decimal?
    @State private var category: SpendCategory
    @State private var failed = false
    @State private var isSaving = false
    @FocusState private var editingNote: Bool
    @FocusState private var editingAmount: Bool
    let favorite: FavoritePayment

    init(favorite: FavoritePayment) {
        self.favorite = favorite
        _note = State(initialValue: favorite.note)
        _amount = State(initialValue: favorite.amount.decimalValue)
        _category = State(initialValue: favorite.category)
    }

    private var value: Money? {
        guard let amount, let money = Money.checked(major: amount, currencyCode: favorite.amount.currencyCode), money.minorUnits > 0 else { return nil }
        return money
    }

    var body: some View {
        NavigationStack {
            Form {
                TextField("Note", text: $note)
                    .limitLength($note, to: TextLimit.name)
                    .focused($editingNote)
                    .submitLabel(.done)
                TextField(favorite.amount.currencyCode, value: $amount, format: .number)
                    .keyboardType(CurrencyKeyboard.type(for: favorite.amount.currencyCode))
                    .focused($editingAmount)
                Picker("Category", selection: $category) {
                    ForEach(store.categories(isIncome: false)) { category in
                        Label { Text(store.categoryName(category)) } icon: { Image.app(store.categorySymbol(category)) }
                            .tag(category)
                    }
                }
                .frame(minHeight: Metrics.minTapTarget)
                if store.favoritePayments.contains(where: { $0.id == favorite.id }) {
                    Button("Remove favorite", role: .destructive) {
                        if store.removeFavorite(id: favorite.id) { dismiss() } else { failed = true }
                    }
                    .frame(minHeight: Metrics.minTapTarget)
                }
            }
            .koppiScrollSurface(.modalForm())
            .navigationTitle("Edit favorite")
            .toolbarTitleDisplayMode(.inline)
            .keyboardDoneButton { editingNote = false; editingAmount = false }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel", role: .cancel) { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    ConfirmToolbarButton("Save") {
                        guard !isSaving, let value else { return }
                        isSaving = true
                        let updated = FavoritePayment(id: favorite.id, note: note.trimmingCharacters(in: .whitespacesAndNewlines), amount: value, category: category)
                        if store.saveFavorite(updated) { dismiss() } else { isSaving = false; failed = true }
                    }
                    .disabled(value == nil || store.isWriteBlocked || store.sharing.isActive || isSaving)
                }
            }
        }
        .alert("Couldn't save favorite", isPresented: $failed) { Button("OK", role: .cancel) {} }
    }
}
