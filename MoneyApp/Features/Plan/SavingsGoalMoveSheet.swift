import SwiftUI

/// Uses the existing transfer mutation boundary. A contribution records a move,
/// not an expense, and a withdrawal records a move, not income.
struct SavingsGoalMoveSheet: View {
    @Environment(MoneyStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @Environment(\.locale) private var locale
    @State private var otherCardID: Card.ID?
    @State private var amount: Decimal?
    @State private var failed = false
    @State private var isSaving = false
    @FocusState private var amountFocused: Bool
    let goal: SavingsGoal
    let withdrawing: Bool

    private var accounts: [Card] {
        store.cards.filter { $0.isActive && $0.isSpendable && $0.currencyCode == goal.target.currencyCode }
    }

    private var money: Money? {
        guard let amount, let value = Money.checked(major: amount, currencyCode: goal.target.currencyCode),
              value.minorUnits > 0 else { return nil }
        return value
    }

    private var source: Card? {
        if withdrawing { return store.goalAccount(goal) }
        return accounts.first { $0.id == otherCardID }
    }

    private var canSave: Bool {
        guard let money, let source, store.goalAccount(goal) != nil,
              accounts.contains(where: { $0.id == otherCardID }) else { return false }
        return store.balance(of: source).minorUnits >= money.minorUnits && !store.isWriteBlocked && !store.sharing.isActive
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Text(goal.name).font(.rowTitle)
                    Picker("Spending account", selection: $otherCardID) {
                        Text("Choose an account").tag(nil as Card.ID?)
                        ForEach(accounts) { card in
                            Text(card.name).tag(Optional(card.id))
                        }
                    }
                    .frame(minHeight: Metrics.minTapTarget)
                    TextField("Amount", value: $amount, format: .number)
                        .keyboardType(CurrencyKeyboard.type(for: goal.target.currencyCode))
                        .focused($amountFocused)
                    Text(goal.target.currencyCode)
                        .font(.rowDetail)
                        .foregroundStyle(Palette.iron)
                    if let source {
                        Text(store.balance(of: source).formatted(locale: locale))
                            .font(.rowDetail)
                            .foregroundStyle(Palette.iron)
                    }
                } footer: {
                    Text("This records a transfer in Koppi. It does not move money at your bank.")
                }
            }
            .koppiScrollSurface(.modalForm())
            .navigationTitle(withdrawing ? "Withdraw from savings" : "Add to savings")
            .toolbarTitleDisplayMode(.inline)
            .keyboardDoneButton { amountFocused = false }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel", role: .cancel) { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    ConfirmToolbarButton("Save") {
                        guard !isSaving, let otherCardID, let money else { return }
                        isSaving = true
                        if store.moveGoalMoney(goalID: goal.id, otherCardID: otherCardID, amount: money, withdrawing: withdrawing) {
                            dismiss()
                        } else {
                            isSaving = false
                            failed = true
                        }
                    }
                    .disabled(!canSave || isSaving)
                }
            }
            .onAppear { if otherCardID == nil { otherCardID = accounts.first?.id } }
        }
        .alert("Couldn't save transfer", isPresented: $failed) {
            Button("OK", role: .cancel) {}
        } message: {
            switch store.goalMoveProblem {
            case .needsRate: Text("Exchange rate unavailable. Update rates in Settings and try again.")
            case .disk: Text("The transfer was not saved. Your balances are unchanged. Try again.")
            default: Text("Check the accounts and available balance, then try again.")
            }
        }
    }
}
