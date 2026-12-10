import SwiftUI

/// Who owes whom. Pushed from Plan. Lending never changes today's number.
struct DebtsView: View {
    @Environment(MoneyStore.self) private var store
    @AppStorage("today.maskBalances") private var maskBalances = false
    @Environment(\.locale) private var locale
    @State private var direction: Debt.Direction = .owedToMe
    @State private var editing: DebtDraft?
    @State private var settledTicks = 0

    var body: some View {
        if maskBalances {
            MaskedFinanceView(title: "Debts")
        } else {
            unmaskedContent
        }
    }

    private var unmaskedContent: some View {
        List {
            Section {
                VStack(alignment: .leading, spacing: 6) {
                    Text(direction == .owedToMe ? "Still owed to you" : "You still owe")
                        .font(.rowDetail)
                        .foregroundStyle(Palette.iron)
                    Text(store.openDebtsTotal(direction).formatted(locale: locale))
                        .font(.screenValue)
                        .tracking(-0.5)
                        .lineLimit(1)
                        .minimumScaleFactor(0.5)
                        .rollingNumber(store.openDebtsTotal(direction).minorUnits)
                    if let next = nextDue {
                        Text("Next due \(next.dueDate ?? .now, format: .relative(presentation: .named)) · \(next.person)")
                            .font(.rowDetail)
                            .foregroundStyle(Palette.iron)
                    }
                }
                .padding(.vertical, 6)
            }

            Section {
                if open.isEmpty {
                    ContentUnavailableView {
                        Label { direction == .owedToMe ? Text("Nobody owes you") : Text("You don't owe anyone") } icon: { Image.app("person.2") }
                    } description: {
                        Text("Write down who, how much and until when. It won't change your daily number.")
                    } actions: {
                        Button("Add a debt", action: add)
                    }
                } else {
                    ForEach(open) { debt in
                        Button {
                            editing = DebtDraft(debt: debt)
                        } label: {
                            DebtRow(debt: debt)
                        }
                        .tint(Palette.ink)
                        .swipeActions(edge: .leading, allowsFullSwipe: true) {
                                Button("Paid back", systemImage: "checkmark") { settle(debt) }
                                    .tint(Palette.ok)
                            }
                            .swipeActions(edge: .trailing) {
                                Button(role: .destructive) {
                                    withAnimation(.appSmooth) { store.deleteDebt(debt) }
                                } label: {
                                    Label { Text("Delete") } icon: { Image.app("trash") }
                                }
                            }
                    }
                }
            }

            if !settled.isEmpty {
                Section("Paid back") {
                    ForEach(settled) { debt in
                        DebtRow(debt: debt)
                            .foregroundStyle(Palette.iron)
                            .swipeActions(edge: .leading) {
                                Button("Mark unpaid", systemImage: "arrow.uturn.backward") {
                                    withAnimation(.appSmooth) { store.reopen(debt) }
                                }
                                .tint(Palette.violetText)
                            }
                            .swipeActions(edge: .trailing) {
                                Button(role: .destructive) {
                                    withAnimation(.appSmooth) { store.deleteDebt(debt) }
                                } label: {
                                    Label { Text("Delete") } icon: { Image.app("trash") }
                                }
                            }
                            .contextMenu {
                                Button("Mark unpaid", systemImage: "arrow.uturn.backward") {
                                    withAnimation(.appSmooth) { store.reopen(debt) }
                                }
                                Button("Delete", systemImage: "trash", role: .destructive) {
                                    withAnimation(.appSmooth) { store.deleteDebt(debt) }
                                }
                            }
                    }
                }
            }

            TabBarPushedListClearance()
        }
        .tabBarIndicatorClearance()
        .listStyle(.insetGrouped)
        .softTopEdge()
        .navigationTitle("Debts")
        .toolbar {
            ToolbarItem(placement: .principal) {
                Picker("Show", selection: $direction) {
                    ForEach(Debt.Direction.allCases) { option in
                        Text(option.title).tag(option)
                    }
                }
                .pickerStyle(.segmented)
                .frame(maxWidth: 240)
            }
            ToolbarItem(placement: .primaryAction) {
                Button("Add a debt", systemImage: "plus", action: add)
            }
        }
        .sheet(item: $editing) { draft in
            DebtEditorSheet(draft: draft)
        }
        .haptic(.success, trigger: settledTicks)
        .haptic(.selection, trigger: direction)
    }

    private var open: [Debt] {
        store.debts
            .filter { $0.isOpen && $0.direction == direction }
            .sorted { ($0.dueDate ?? .distantFuture) < ($1.dueDate ?? .distantFuture) }
    }

    private var settled: [Debt] {
        store.debts
            .filter { !$0.isOpen && $0.direction == direction }
            .sorted { ($0.settledOn ?? .distantPast) > ($1.settledOn ?? .distantPast) }
    }

    private var nextDue: Debt? {
        open.first { $0.dueDate != nil }
    }

    private func add() {
        editing = DebtDraft(direction: direction, currencyCode: store.currencyCode)
    }

    private func settle(_ debt: Debt) {
        withAnimation(.appSmooth) { store.settle(debt) }
        settledTicks += 1
    }
}

#Preview {
    NavigationStack {
        DebtsView()
    }
    .environment(MoneyStore.sample())
}
