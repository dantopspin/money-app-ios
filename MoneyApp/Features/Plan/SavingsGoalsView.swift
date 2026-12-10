import SwiftUI

struct SavingsGoalsView: View {
    @Environment(MoneyStore.self) private var store
    @AppStorage("today.maskBalances") private var maskBalances = false
    @Environment(\.locale) private var locale
    @State private var editor: GoalEditorTarget?

    var body: some View {
        if maskBalances {
            MaskedFinanceView(title: "Savings goals")
        } else {
            unmaskedContent
        }
    }

    private var unmaskedContent: some View {
        List {
            if store.sharing.isActive {
                Text("Savings goals are available for personal plans only.")
                    .font(.rowDetail)
            }
            if store.savingsGoals.isEmpty {
                Section {
                    if store.sharing.isActive {
                        AppEmptyState(title: "Savings goals", description: "Savings goals are available for personal plans only.", symbol: "target")
                    } else if store.availableGoalAccounts().isEmpty {
                        AppEmptyState(title: "No eligible savings account", description: "Create a non-spendable card in Settings to track savings.", symbol: "target")
                    } else {
                        AppEmptyState(title: "No savings goals yet", description: "Set a target for a savings account and track its actual balance.", symbol: "target") {
                            EmptyStateAction(title: "Add savings goal") { editor = .new }
                                .disabled(store.isWriteBlocked)
                        }
                    }
                }
                .listRowBackground(Color.clear)
            }
            ForEach(Array(store.savingsGoals.enumerated()), id: \.offset) { _, goal in
                Button {
                    editor = .edit(goal)
                } label: {
                    VStack(alignment: .leading, spacing: Metrics.rowTextSpacing) {
                        Text(goal.name)
                            .font(.rowTitle)
                            .foregroundStyle(Palette.ink)
                        if let card = store.goalAccount(goal),
                           let fraction = goal.progress(balance: store.balance(of: card)) {
                            let balance = store.balance(of: card)
                            Text(Money(minorUnits: max(0, balance.minorUnits), currencyCode: balance.currencyCode).formatted(locale: locale))
                                .font(.tileValue)
                                .foregroundStyle(Palette.ink)
                            ProgressView(value: fraction)
                                .tint(Palette.violetText)
                                .accessibilityLabel(Text("Goal progress"))
                                .accessibilityValue(Text(fraction.formatted(.percent.precision(.fractionLength(0)))))
                            Text(goal.target.formatted(locale: locale))
                                .font(.rowDetail)
                                .foregroundStyle(Palette.iron)
                            if goal.isComplete(balance: balance) {
                                Text("Goal reached")
                                    .font(.rowDetail)
                                    .foregroundStyle(Palette.ok)
                            } else if let deadline = goal.deadline, let contribution = SavingsGoalForecast.requiredMonthlyContribution(target: goal.target, balance: balance, today: store.startOfToday, deadline: deadline, calendar: store.calendar) {
                                Text("Save about \(contribution.formatted(locale: locale)) per month to reach your goal.")
                                    .font(.rowDetail)
                                    .foregroundStyle(Palette.iron)
                            }
                            if !goal.isComplete(balance: balance),
                               let net = SavingsGoalForecast.recentContributions(card: card, payments: store.payments, today: store.startOfToday, calendar: store.calendar),
                               let forecast = SavingsGoalForecast.completionDate(target: goal.target, balance: balance, netContributions: net, observedDays: 90, today: store.startOfToday, calendar: store.calendar) {
                                Text("Estimated completion: \(forecast.formatted(.dateTime.day().month(.abbreviated).year().locale(locale)))")
                                    .font(.rowDetail)
                                    .foregroundStyle(Palette.iron)
                                Text("Based on net transfers over the last 90 days.")
                                    .font(.rowDetail)
                                    .foregroundStyle(Palette.iron)
                            }
                        } else {
                            Text("Inactive goal. Its account or target is unavailable. Edit the goal or remove invalid metadata.")
                                .font(.rowDetail)
                                .foregroundStyle(Palette.careText)
                        }
                        if let deadline = goal.deadline {
                            Text(deadline.formatted(date: .abbreviated, time: .omitted))
                                .font(.rowDetail)
                                .foregroundStyle(Palette.iron)
                        }
                    }
                    .frame(maxWidth: .infinity, minHeight: Metrics.minTapTarget, alignment: .leading)
                    .accessibilityElement(children: .combine)
                }
                .buttonStyle(.pressable)
                .disabled(store.sharing.isActive || store.isWriteBlocked)
                if let account = store.goalAccount(goal) {
                    let canMove = store.cards.contains { $0.isSpendable && $0.currencyCode == account.currencyCode }
                    Button("Add to savings") { editor = .move(goal, withdrawing: false) }
                        .frame(minHeight: Metrics.minTapTarget)
                        .disabled(!canMove || store.sharing.isActive || store.isWriteBlocked)
                    Button("Withdraw from savings") { editor = .move(goal, withdrawing: true) }
                        .frame(minHeight: Metrics.minTapTarget)
                        .disabled(!canMove || store.balance(of: account).minorUnits <= 0 || store.sharing.isActive || store.isWriteBlocked)
                }
            }
            TabBarPushedListClearance()
        }
        .tabBarIndicatorClearance()
        .scrollContentBackground(.hidden)
        .background(Palette.ground)
        .nativeInteractivePop()
        .navigationTitle("Savings goals")
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button {
                    editor = .new
                } label: {
                    Image.app("plus")
                }
                .accessibilityLabel(Text("Add savings goal"))
                .disabled(store.isWriteBlocked || store.sharing.isActive || store.availableGoalAccounts().isEmpty)
            }
        }
        .sheet(item: $editor) { target in
            switch target {
            case .new: SavingsGoalEditor(goal: nil)
            case .edit(let goal): SavingsGoalEditor(goal: goal)
            case .move(let goal, let withdrawing): SavingsGoalMoveSheet(goal: goal, withdrawing: withdrawing)
            }
        }
    }
}

private enum GoalEditorTarget: Identifiable {
    case new, edit(SavingsGoal), move(SavingsGoal, withdrawing: Bool)
    var id: String {
        switch self {
        case .new: "new"
        case .edit(let goal): goal.id.uuidString
        case .move(let goal, let withdrawing): goal.id.uuidString + (withdrawing ? "withdraw" : "contribute")
        }
    }
}

private struct SavingsGoalEditor: View {
    @Environment(MoneyStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    private enum GoalAlert: Identifiable {
        case saveFailed
        case deleteFailed

        var id: Self { self }
        var title: LocalizedStringKey {
            switch self {
            case .saveFailed: "Couldn't save goal"
            case .deleteFailed: "Couldn't delete goal"
            }
        }
    }

    @State private var name: String
    @State private var cardID: Card.ID?
    @State private var amount: Decimal?
    @State private var hasDeadline: Bool
    @State private var deadline: Date
    @State private var alert: GoalAlert?
    @State private var confirmDelete = false
    @FocusState private var nameFocused: Bool
    @FocusState private var amountFocused: Bool
    let goal: SavingsGoal?

    init(goal: SavingsGoal?) {
        self.goal = goal
        _name = State(initialValue: goal?.name ?? "")
        _cardID = State(initialValue: goal?.cardID)
        _amount = State(initialValue: goal?.target.decimalValue)
        _hasDeadline = State(initialValue: goal?.deadline != nil)
        _deadline = State(initialValue: goal?.deadline ?? .now)
    }

    private var accounts: [Card] {
        var result = store.availableGoalAccounts(excluding: goal?.id)
        if let goal, let existing = store.goalAccount(goal), !result.contains(where: { $0.id == existing.id }) {
            result.append(existing)
        }
        return result
    }

    private var target: Money? {
        guard let card = accounts.first(where: { $0.id == cardID }), let amount,
              let value = Money.checked(major: amount, currencyCode: card.currencyCode), value.minorUnits > 0 else { return nil }
        return value
    }

    var body: some View {
        NavigationStack {
            Form {
                TextField("Goal name", text: $name)
                    .limitLength($name, to: TextLimit.name)
                    .focused($nameFocused)
                Picker("Savings account", selection: $cardID) {
                    Text("Choose an account").tag(nil as Card.ID?)
                    ForEach(accounts) { card in
                        Text(card.name + " · " + card.currencyCode).tag(Optional(card.id))
                    }
                }
                .frame(minHeight: Metrics.minTapTarget)
                .onChange(of: cardID) { old, new in
                    guard old != nil, old != new else { return }
                    if accounts.first(where: { $0.id == old })?.currencyCode != accounts.first(where: { $0.id == new })?.currencyCode {
                        amount = nil
                    }
                }
                TextField("Target amount", value: $amount, format: .number)
                    .keyboardType(.decimalPad)
                    .focused($amountFocused)
                Toggle("Set a deadline", isOn: $hasDeadline)
                if hasDeadline {
                    DatePicker("Deadline", selection: $deadline, displayedComponents: .date)
                }
                if let goal {
                    Section {
                        Button("Delete goal", role: .destructive) { confirmDelete = true }
                    } footer: {
                        Text("Deleting a goal keeps your account and all its money.")
                    }
                    .confirmationDialog("Delete goal?", isPresented: $confirmDelete, titleVisibility: .visible) {
                        Button("Delete goal", role: .destructive) {
                            if store.deleteGoal(id: goal.id) { dismiss() } else { alert = .deleteFailed }
                        }
                    }
                }
            }
            .navigationTitle(goal == nil ? "New savings goal" : "Edit savings goal")
            .toolbarTitleDisplayMode(.inline)
            .keyboardDoneButton { nameFocused = false; amountFocused = false }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel", role: .cancel) { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    ConfirmToolbarButton("Save", action: save)
                        .disabled(target == nil || name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
            .onAppear {
                if goal == nil, cardID == nil { cardID = accounts.first?.id }
            }
        }
        .alert(
            alert?.title ?? "",
            isPresented: Binding(get: { alert != nil }, set: { if !$0 { alert = nil } })
        ) { Button("OK", role: .cancel) {} }
    }

    private func save() {
        guard let cardID, let target else { return }
        let value = SavingsGoal(id: goal?.id ?? UUID(), cardID: cardID,
                                name: name.trimmingCharacters(in: .whitespacesAndNewlines),
                                target: target, deadline: hasDeadline ? deadline : nil)
        if store.saveGoal(value) { dismiss() } else { alert = .saveFailed }
    }
}
