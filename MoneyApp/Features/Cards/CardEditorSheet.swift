import SwiftUI

/// Create or edit a card in one screen, with the card itself updating live on top.
/// (Traty walks you through 6 coach marks for the same thing.)
struct CardEditorSheet: View {
    private enum SaveGate: Equatable {
        case idle
        case checkingEntitlement
        case blocked
    }

    private enum SubSheet: Identifiable {
        case reconcile(Card.ID)
        var id: String {
            switch self {
            case .reconcile(let cardID): "reconcile.\(cardID)"
            }
        }
    }

    private enum Dialog: Identifiable {
        case archive(Card.ID)
        case delete
        case goalChange
        var id: String {
            switch self {
            case .archive(let cardID): "archive.\(cardID)"
            case .delete: "delete"
            case .goalChange: "goalChange"
            }
        }
    }

    @Environment(MoneyStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @Environment(PurchaseManager.self) private var purchases
    @State private var model: CardEditorModel
    @State private var saveGate: SaveGate = .idle
    @State private var saveTask: Task<Void, Never>?
    @State private var sheet: SubSheet?
    @State private var dialog: Dialog?
    @FocusState private var isNameFocused: Bool
    private let onSaved: (@MainActor (Card) -> Void)?

    init(card: Card? = nil, defaultCurrency: String, onSaved: (@MainActor (Card) -> Void)? = nil) {
        _model = State(initialValue: CardEditorModel(card: card, defaultCurrency: defaultCurrency))
        self.onSaved = onSaved
    }

    @ScaledMetric(relativeTo: .body) private var previewHeight: CGFloat = 196
    @ScaledMetric(relativeTo: .body) private var previewPeek: CGFloat = 56
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @FocusState private var isBalanceFocused: Bool
    @FocusState private var isLastFourFocused: Bool

    var body: some View {
        @Bindable var model = model

        NavigationStack {
            ProFeatureGate(feature: .additionalCards, requiresPro: !model.isEditing,
                           forceLocked: saveGate == .blocked, onUnlocked: { saveGate = .idle }) {
            ScrollViewReader { proxy in
            Form {
                Section {
                    StackCardFace(card: model.preview(balance: model.editingID.flatMap { store.card(id: $0) }.map { store.balance(of: $0) } ?? store.balance(of: model.makeCard())), height: dynamicTypeSize.isAccessibilitySize ? max(360, previewHeight * 1.30) : min(previewHeight, 300), peek: dynamicTypeSize.isAccessibilitySize ? max(104, min(previewPeek * 1.35, 170)) : min(previewPeek, 96), isExpanded: false, showsFullFace: true)
                        .animation(.appSnappy, value: model.tint)
                        .listRowInsets(EdgeInsets())
                        .listRowBackground(Color.clear)
                }

                Section {
                    TextField("Name, like Everyday or Cash", text: $model.name)
                        .limitLength($model.name, to: TextLimit.name)
                        .focused($isNameFocused)
                        .textInputAutocapitalization(.words)
                        .submitLabel(.done)
                    CardTintPicker(selection: $model.tint)
                }

                Section {
                    if !model.isEditing {
                        TextField("Money on it now", value: $model.openingBalance, format: .number)
                            // With a minus key: a credit card starts owing (−1 240).
                            .keyboardType(CurrencyKeyboard.type(for: model.currencyCode, allowsNegative: true))
                            .focused($isBalanceFocused)
                            .id("openingBalance")
                    }
                    CurrencyPicker(currencyCode: $model.currencyCode)
                        .disabled(hasPayments || hasAdjustments)
                        .onChange(of: model.currencyCode) { old, new in
                            guard !model.isEditing, old != new else { return }
                            model.openingBalance = nil
                        }
                    TextField("Last 4 digits (optional)", text: $model.lastFour)
                        .keyboardType(.numberPad)
                        .focused($isLastFourFocused)
                } footer: {
                    if hasPayments || hasAdjustments {
                        Text("The currency is locked because this card has payments.")
                    } else {
                        Text("The starting money is never counted as money in.")
                    }
                }

                Section {
                    Toggle("Money I live on", isOn: $model.isSpendable)
                } footer: {
                    Text("Your daily number is shared out from the cards you live on. Turn this off for a credit card or a savings pot: it still shows here and in History, it just isn't money to spend.")
                }

                if model.isEditing, !store.sharing.isActive, let editingID = model.editingID {
                    Section {
                        Button("Reconcile balance") {
                            sheet = .reconcile(editingID)
                        }
                        .frame(minHeight: Metrics.minTapTarget)
                    } footer: {
                        Text("Compare recorded balance with your bank statement and log a dated correction outside income and expense totals.")
                    }
                    Section {
                        if store.card(id: editingID)?.isActive == true {
                            Button("Archive card") {
                                dialog = .archive(editingID)
                            }
                            .disabled(!store.canArchiveCard(id: editingID))
                            .frame(minHeight: Metrics.minTapTarget)
                        } else {
                            Button("Restore card") {
                                if store.restoreCard(id: editingID) { dismiss() }
                            }
                            .frame(minHeight: Metrics.minTapTarget)
                        }
                    } footer: {
                        if store.card(id: editingID)?.isActive == true {
                            Text("Archiving hides the card from new transactions while preserving your full history.")
                        } else {
                            Text("Restoring makes this card available for new transactions again.")
                        }
                    }
                }
                if model.isEditing, let editingID = model.editingID {
                    let canDelete = store.canDeleteCard(id: editingID)
                    Section {
                        Button("Delete card", role: .destructive) {
                            dialog = .delete
                        }
                        .disabled(!canDelete)
                    } footer: {
                        if !canDelete {
                            Text("You need at least one card.")
                        }
                    }
                }
            }
            .koppiScrollSurface(.modalForm())
            .onChange(of: isBalanceFocused) { _, focused in
                if focused {
                    withAnimation(reduceMotion ? nil : .appSnappy) {
                        proxy.scrollTo("openingBalance", anchor: .center)
                    }
                }
            }
            }
            .navigationTitle(model.isEditing ? "Edit card" : "New card")
            .keyboardDoneButton { isNameFocused = false; isBalanceFocused = false; isLastFourFocused = false }
            .toolbarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel", role: .cancel) {
                        saveTask?.cancel()
                        dismiss()
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    ConfirmToolbarButton(model.isEditing ? "Save" : "Add card") {
                        if let id = model.editingID, let old = store.card(id: id),
                           store.hasLinkedSavingsGoal(cardID: id),
                           old.isSpendable != model.isSpendable || old.currencyCode != model.currencyCode {
                            dialog = .goalChange
                        } else {
                            beginSave()
                        }
                    }
                    .disabled(!model.canSave || saveGate == .checkingEntitlement)
                }
            }
            .confirmationDialog(
                dialogTitle,
                isPresented: Binding(get: { dialog != nil }, set: { if !$0 { dialog = nil } }),
                titleVisibility: .visible,
                presenting: dialog
            ) { current in
                switch current {
                case .archive(let editingID):
                    Button("Archive card") {
                        if store.archiveCard(id: editingID) { dismiss() }
                    }
                case .delete:
                    Button("Delete card and its payments", role: .destructive, action: delete)
                case .goalChange:
                    Button("Continue", action: beginSave)
                }
            } message: { current in
                switch current {
                case .archive:
                    Text("Retires this card from new transactions, Quick Log, and spendable daily cash. All historical transactions, balances, and net worth stay intact. You can restore it anytime in Settings.")
                case .delete:
                    if let id = model.editingID, store.hasLinkedSavingsGoal(cardID: id) {
                        Text("This card is linked to a savings goal. The goal will become inactive. Its payments and linked transfers will be deleted. This cannot be undone.")
                    } else {
                        Text("Its payments and both sides of any linked transfers are deleted too. This can't be undone.")
                    }
                case .goalChange:
                    Text("Changing the account type or currency may make its savings goal inactive. The goal will be kept.")
                }
            }
            .onDisappear {
                saveTask?.cancel()
                saveTask = nil
            }
            .sheet(item: $sheet) { current in
                switch current {
                case .reconcile(let editingID):
                    AccountReconciliationSheet(cardID: editingID)
                }
            }
            }
        }
        .presentationDetents([.large])
    }

    private var dialogTitle: LocalizedStringKey {
        switch dialog {
        case .archive: "Archive this card?"
        case .delete: "Delete this card?"
        case .goalChange: "Change linked savings account?"
        case nil: ""
        }
    }

    private var hasAdjustments: Bool {
        guard let id = model.editingID, let card = store.card(id: id) else { return false }
        return !(card.balanceAdjustments ?? []).isEmpty
    }

    private var hasPayments: Bool {
        guard let id = model.editingID else { return false }
        return store.payments.contains { $0.touchesCard(id) }
    }

    private func beginSave() {
        saveTask?.cancel()
        saveTask = Task { await save() }
    }

    private func save() async {
        guard model.canSave, !store.isWriteBlocked else { return }
        guard saveGate != .checkingEntitlement else { return }
        saveGate = .checkingEntitlement
        var card = model.makeCard()
        if let id = model.editingID, let existing = store.card(id: id) {
            card.openingBalance = existing.openingBalance
            card.balanceAdjustments = existing.balanceAdjustments
        }
        do {
            try await store.saveCardWithEntitlement(card)
        } catch ProAccessError.subscriptionRequired {
            await purchases.refreshEntitlements()
            guard !Task.isCancelled else { saveGate = .idle; return }
            saveGate = .blocked
            return
        } catch {
            saveGate = .idle
            return
        }
        saveGate = .idle
        saveTask = nil
        onSaved?(card)
        dismiss()
    }

    private func delete() {
        guard let id = model.editingID else { return }
        store.deleteCard(id: id)
        dismiss()
    }
}
