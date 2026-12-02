import SwiftUI

/// Changes the pay cycle: when payday is, how often it comes round, and which
/// cards the daily number is allowed to spend from.
///
/// These were fixed at onboarding and could not be changed afterwards, which made
/// a wrong payday permanent and left no way out of a cycle that had drifted.
struct EditPlanSheet: View {
    @Environment(MoneyStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @Environment(\.locale) private var locale

    @State private var payday: Date
    @State private var rhythm: PayRhythm
    @State private var stagedSpendable: [Card.ID: Bool] = [:]

    init(plan: SpendingPlan) {
        _payday = State(initialValue: plan.end)
        _rhythm = State(initialValue: plan.rhythm ?? .monthly)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    DatePicker("Next payday", selection: $payday, in: tomorrow..., displayedComponents: .date)
                    Picker("Comes round", selection: $rhythm) {
                        ForEach(PayRhythm.allCases) { option in
                            Text(option.title).tag(option)
                        }
                    }
                } header: {
                    SettingsHeader("Payday")
                } footer: {
                    Text("Your money has to last until then. When payday passes, the next cycle opens by itself and your bills move to their next dates.")
                }

                Section {
                    ForEach(store.cards) { card in
                        Toggle(isOn: spendableBinding(for: card)) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(card.name)
                                    .font(.rowTitle)
                                Text(store.balance(of: card).formatted(locale: locale))
                                    .font(.rowDetail)
                                    .foregroundStyle(Palette.iron)
                            }
                        }
                    }
                    LabeledContent("You can spend") {
                        Text(previewCash.formatted(locale: locale))
                            .font(.medeo(17, weight: .medium, relativeTo: .body))
                            .foregroundStyle(Palette.ink)
                    }
                } header: {
                    SettingsHeader("Money you live on")
                } footer: {
                    Text("Your daily number is shared out from these cards. Leave a credit card or a savings pot off: it still shows in Cards, it just isn't money to spend.")
                }

                Section {
                    LabeledContent("This cycle") {
                        Text(store.plan.limit.formatted(locale: locale))
                            .font(.medeo(17, relativeTo: .body))
                            .foregroundStyle(Palette.iron)
                    }
                } footer: {
                    Text("Worked out from the cards above, so money arriving before payday raises it.")
                }
            }
            .navigationTitle("Your plan")
            .toolbarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel", role: .cancel) { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        guard !store.isWriteBlocked else { return }
                        for index in store.cards.indices {
                            if let staged = stagedSpendable[store.cards[index].id] {
                                store.cards[index].isSpendable = staged
                            }
                        }
                        store.updatePlan(payday: payday, rhythm: rhythm)
                        dismiss()
                    }
                    .buttonStyle(.glassProminent)
                }
            }
        }
    }

    private var previewCash: Money {
        let cards = store.cards.map { card in
            var copy = card
            copy.isSpendable = stagedSpendable[card.id] ?? card.isSpendable
            return copy
        }
        let value = CycleRoller.spendableCash(at: tomorrow, cards: cards, payments: store.payments, currencyCode: store.currencyCode, convert: { store.rates?.convert($0, to: store.currencyCode) })
        return Money(minorUnits: value, currencyCode: store.currencyCode)
    }

    private var tomorrow: Date {
        store.calendar.date(byAdding: .day, value: 1, to: store.startOfToday) ?? store.startOfToday
    }

    private func spendableBinding(for card: Card) -> Binding<Bool> {
        Binding(
            get: { stagedSpendable[card.id] ?? card.isSpendable },
            set: { stagedSpendable[card.id] = $0 }
        )
    }
}
