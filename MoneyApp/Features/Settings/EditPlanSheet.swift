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
    @State private var reserved: Decimal?
    @State private var saveFailed = false
    @State private var saveResult: MoneyStore.PlanDraftResult = .saved
    @State private var stagedSpendable: [Card.ID: Bool] = [:]

    init(plan: SpendingPlan) {
        _payday = State(initialValue: plan.end)
        _rhythm = State(initialValue: plan.rhythm ?? .monthly)
        _reserved = State(initialValue: Money(minorUnits: plan.setAside ?? 0, currencyCode: plan.currencyCode).decimalValue)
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
                        .disabled(!card.isActive || store.hasLinkedSavingsGoal(cardID: card.id))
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
                    TextField("Put aside", value: $reserved, format: .number)
                        .keyboardType(.decimalPad)
                        .frame(minHeight: Metrics.minTapTarget)
                        .accessibilityIdentifier("plan.edit.reserve")
                } footer: {
                    VStack(alignment: .leading, spacing: Metrics.rowTextSpacing) {
                        Text("Maximum reserve: \(Money(minorUnits: reserveCap, currencyCode: store.currencyCode).formatted(locale: locale))")
                        if reservedMoney == nil {
                            Text("Enter a valid nonnegative amount.").foregroundStyle(Palette.over)
                        } else if let amount = reservedMoney, amount.minorUnits > reserveCap {
                            Text("The reserve exceeds available funds.").foregroundStyle(Palette.over)
                        }
                        Text("Reserve money before payday. Changes apply only when you save.")
                    }
                }

                Section {
                    LabeledContent("This cycle") {
                        Text(previewCycleLimit.formatted(locale: locale))
                            .font(.medeo(17, relativeTo: .body))
                            .foregroundStyle(Palette.iron)
                    }
                } footer: {
                    if !stagedCards.contains(where: \.isSpendable) {
                        Text("No cards are selected as money you live on, so your daily number will be zero.")
                    } else {
                        Text("Worked out from the cards above, so money arriving before payday raises it.")
                    }
                }
            }
            .alert("Couldn't save", isPresented: $saveFailed) { Button("OK", role: .cancel) {} } message: {
                switch saveResult {
                case .invalidAmount: Text("Enter a valid nonnegative amount.")
                case .exceedsReserve: Text("The reserve exceeds available funds.")
                case .unavailableAccount: Text("Your account selection is no longer valid.")
                case .writeFailed, .saved: Text("Could not write to storage. Your previous plan was kept.")
                }
            }
            .navigationTitle("Your plan")
            .toolbarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel", role: .cancel) { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    ConfirmToolbarButton("Save") {
                        guard let amount = reservedMoney else { return }
                        saveResult = store.commitPlanDraftDetailed(payday: payday, rhythm: rhythm, spendable: stagedSpendable, setAside: amount.minorUnits)
                        if saveResult == .saved { dismiss() }
                        else { saveFailed = true }
                    }
                    .disabled(store.isWriteBlocked || reservedMoney == nil || (reservedMoney?.minorUnits ?? 0) > reserveCap)
                }
            }
        }
    }

    private var reserveCap: Int {
        store.planDraftReserveCap(payday: payday, spendable: stagedSpendable)
    }

    private var reservedMoney: Money? {
        guard let reserved, reserved >= 0 else { return nil }
        return Money.checked(major: reserved, currencyCode: store.currencyCode)
    }

    private var stagedCards: [Card] {
        store.cards.map { card in
            var copy = card
            copy.isSpendable = stagedSpendable[card.id] ?? card.isSpendable
            return copy
        }
    }

    private var previewCash: Money {
        let value = CycleRoller.spendableCash(at: tomorrow, cards: stagedCards, payments: store.payments, currencyCode: store.currencyCode, convert: { store.rates?.convert($0, to: store.currencyCode) })
        return Money(minorUnits: value, currencyCode: store.currencyCode)
    }

    private var previewCycleLimit: Money {
        guard store.plan.cycleOpeningCash != nil else { return store.plan.limit }
        var previewPlan = store.plan
        previewPlan.end = max(store.calendar.startOfDay(for: payday), tomorrow)
        previewPlan.cycleOpeningCash = CycleRoller.spendableCash(
            at: previewPlan.start,
            cards: stagedCards,
            payments: store.payments,
            currencyCode: store.currencyCode,
            convert: { store.rates?.convert($0, to: store.currencyCode) }
        )
        return CycleRoller.limit(for: previewPlan, payments: store.payments, cards: stagedCards) ?? store.plan.limit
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
