import SwiftUI

/// Manage scheduled recurring income (salary, freelance payments).
/// Expected income never counts as spendable money until explicitly confirmed.
struct RecurringIncomesView: View {
    @Environment(MoneyStore.self) private var store
    @AppStorage("today.maskBalances") private var maskBalances = false
    @Environment(\.locale) private var locale
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @State private var sheet: Sheet?
    @State private var confirmedTicks = 0
    @State private var errorShown = false

    private enum Sheet: Identifiable {
        case add
        case edit(RecurringIncome)
        var id: String {
            switch self {
            case .add: "add"
            case .edit(let item): item.id.uuidString
            }
        }
    }

    var body: some View {
        if maskBalances {
            MaskedFinanceView(title: "Recurring income")
        } else {
            unmaskedContent
        }
    }

    private var unmaskedContent: some View {
        List {
            if store.activeRecurringIncomes.isEmpty {
                Section {
                    AppEmptyState(title: "No recurring income", description: "Add expected salary or freelance payments to track when money is due. Expected income is never counted as spendable until you confirm it arrived.", symbol: "arrow.down.circle") {
                        if !store.sharing.isActive && !store.activeCards.isEmpty {
                            EmptyStateAction(title: "Add income") { sheet = .add }
                                .disabled(store.isWriteBlocked)
                        }
                    }
                }
                .listRowBackground(Color.clear)
            } else {
                Section {
                    ForEach(store.activeRecurringIncomes) { income in
                        incomeRow(income)
                    }
                } footer: {
                    Text("Expected income does not raise your daily allowance until you tap Mark received.")
                }
            }

            TabBarPushedListClearance()
        }
        .koppiScrollSurface(.collectionList)
        .listStyle(.insetGrouped)
        .scrollContentBackground(.hidden)
        .background(Palette.ground)
        .nativeInteractivePop()
        .navigationTitle("Recurring income")
        .toolbarTitleDisplayMode(.inlineLarge)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button { sheet = .add } label: {
                    Label { Text("Add income") } icon: { Image.app("plus") }
                }
                .disabled(store.isWriteBlocked || store.sharing.isActive || store.activeCards.isEmpty)
            }
        }
        .sheet(item: $sheet) { target in
            switch target {
            case .add:
                RecurringIncomeEditorSheet(editing: nil)
            case .edit(let income):
                RecurringIncomeEditorSheet(editing: income)
            }
        }
        .haptic(.success, trigger: confirmedTicks)
        .alert("Couldn't confirm income", isPresented: $errorShown) {
            Button("OK", role: .cancel) {}
        }
    }

    @ViewBuilder
    private func incomeRow(_ income: RecurringIncome) -> some View {
        let cardName = store.card(id: income.cardID)?.name ?? ""
        let isDue = store.calendar.startOfDay(for: income.nextExpectedDate) <= store.startOfToday
        let headerLayout = dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: Metrics.rowTextSpacing))
            : AnyLayout(HStackLayout(spacing: Metrics.rowSpacing))
        VStack(alignment: .leading, spacing: Metrics.rowSpacing) {
            headerLayout {
                VStack(alignment: .leading, spacing: 2) {
                    Text(income.name)
                        .font(.rowTitle)
                        .foregroundStyle(Palette.ink)
                    Text("\(cardName) · \(income.repeats.title)")
                        .font(.rowDetail)
                        .foregroundStyle(Palette.iron)
                    Text("Next expected \(income.nextExpectedDate.formatted(.dateTime.day().month(.abbreviated).year().locale(locale)))")
                        .font(.caption)
                        .foregroundStyle(isDue ? Palette.violetText : Palette.iron)
                }
                if !dynamicTypeSize.isAccessibilitySize { Spacer(minLength: 8) }
                Text(income.amount.formatted(locale: locale))
                    .font(.rowValue)
                    .foregroundStyle(Palette.ok)
                    .monospacedDigit()
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
                    .layoutPriority(1)
            }

            HStack(spacing: 8) {
                Button("Mark received") {
                    if store.confirmRecurringIncome(id: income.id, expectedDate: income.nextExpectedDate) {
                        confirmedTicks += 1
                    } else {
                        errorShown = true
                    }
                }
                .buttonStyle(.borderedProminent)
                .tint(Palette.violet)
                .foregroundStyle(Palette.inkInverse)
                .frame(minHeight: Metrics.minTapTarget)
                .disabled(!isDue || store.isWriteBlocked || store.sharing.isActive)

                Button("Edit") {
                    sheet = .edit(income)
                }
                .buttonStyle(.bordered)
                .frame(minHeight: Metrics.minTapTarget)
                .disabled(store.isWriteBlocked || store.sharing.isActive)
            }
            .font(.medeo(15, weight: .semibold, relativeTo: .subheadline))
        }
        .padding(.vertical, 4)
        .swipeActions(edge: .trailing) {
            Button("Cancel", role: .destructive) {
                _ = store.cancelRecurringIncome(id: income.id)
            }
        }
    }
}

struct RecurringIncomeEditorSheet: View {
    @Environment(MoneyStore.self) private var store
    @Environment(\.dismiss) private var dismiss

    private let editing: RecurringIncome?
    @State private var name: String
    @State private var amount: Decimal?
    @State private var cardID: Card.ID
    @State private var repeats: Bill.Repeat
    @State private var nextExpectedDate: Date
    @State private var failed = false
    @State private var isSaving = false
    @FocusState private var nameFocused: Bool
    @FocusState private var amountFocused: Bool

    init(editing: RecurringIncome?) {
        self.editing = editing
        _name = State(initialValue: editing?.name ?? "")
        _amount = State(initialValue: editing?.amount.decimalValue)
        _cardID = State(initialValue: editing?.cardID ?? MoneyStore.shared.defaultCard?.id ?? UUID())
        _repeats = State(initialValue: editing?.repeats ?? .monthly)
        _nextExpectedDate = State(initialValue: editing?.nextExpectedDate ?? .now)
    }

    private var selectedCard: Card? {
        store.activeCards.first(where: { $0.id == cardID })
    }

    private var parsedMoney: Money? {
        guard let amount, let card = selectedCard,
              let money = Money.checked(major: amount, currencyCode: card.currencyCode),
              money.minorUnits > 0 else { return nil }
        return money
    }

    private var earliestDate: Date {
        guard let last = editing?.lastConfirmedDate else { return .distantPast }
        return store.calendar.date(byAdding: .day, value: 1, to: store.calendar.startOfDay(for: last)) ?? last
    }

    private var activeCurrency: String {
        selectedCard?.currencyCode ?? store.currencyCode
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Name (e.g. Salary)", text: $name)
                        .limitLength($name, to: TextLimit.name)
                        .focused($nameFocused)
                        .submitLabel(.done)
                    TextField(activeCurrency, value: $amount, format: .number)
                        .keyboardType(CurrencyKeyboard.type(for: activeCurrency))
                        .id("income-amount-\(activeCurrency)")
                        .focused($amountFocused)
                }

                Section {
                    Picker("Account", selection: $cardID) {
                        ForEach(store.activeCards) { card in
                            Text("\(card.name) (\(card.currencyCode))").tag(card.id)
                        }
                    }
                    .onChange(of: cardID) { old, new in
                        guard old != new else { return }
                        let oldCurrency = store.card(id: old)?.currencyCode
                        let newCurrency = store.card(id: new)?.currencyCode
                        if oldCurrency != newCurrency { amount = nil }
                    }
                    Picker("Repeats", selection: $repeats) {
                        ForEach(Bill.Repeat.allCases, id: \.self) { option in
                            Text(option.title).tag(option)
                        }
                    }
                    DatePicker("Next expected", selection: $nextExpectedDate, in: earliestDate..., displayedComponents: .date)
                } footer: {
                    Text("Expected income appears in Plan and stays out of your spendable allowance until you confirm it.")
                }

                if let editing {
                    Section {
                        Button("Cancel recurring income", role: .destructive) {
                            if store.cancelRecurringIncome(id: editing.id) {
                                dismiss()
                            } else {
                                failed = true
                            }
                        }
                        .frame(minHeight: Metrics.minTapTarget)
                    }
                }
            }
            .navigationTitle(editing == nil ? "New recurring income" : "Edit recurring income")
            .toolbarTitleDisplayMode(.inline)
            .keyboardDoneButton { nameFocused = false; amountFocused = false }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel", role: .cancel) { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    ConfirmToolbarButton("Save") { save() }
                        .disabled(parsedMoney == nil || name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || selectedCard == nil || store.isWriteBlocked || store.sharing.isActive || isSaving)
                }
            }
            .onAppear {
                if !store.activeCards.contains(where: { $0.id == cardID }), let first = store.activeCards.first {
                    cardID = first.id
                }
            }
        }
        .alert("Couldn't save recurring income", isPresented: $failed) {
            Button("OK", role: .cancel) {}
        }
    }

    private func save() {
        guard !isSaving, let money = parsedMoney, let card = selectedCard else { return }
        isSaving = true
        let item = RecurringIncome(
            id: editing?.id ?? UUID(),
            name: name.trimmingCharacters(in: .whitespacesAndNewlines),
            amount: money,
            cardID: card.id,
            category: editing?.category ?? .income,
            repeats: repeats,
            nextExpectedDate: nextExpectedDate,
            isActive: true,
            lastConfirmedDate: editing?.lastConfirmedDate
        )
        if let editing, !store.activeRecurringIncomes.contains(editing) {
            isSaving = false
            failed = true
            return
        }
        if store.saveRecurringIncome(item) {
            dismiss()
        } else {
            isSaving = false
            failed = true
        }
    }
}
