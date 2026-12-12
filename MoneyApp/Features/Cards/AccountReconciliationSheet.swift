import SwiftUI

/// Explicit account reconciliation sheet built on Koppi's dated `BalanceAdjustment` ledger.
/// Shows recorded balance vs actual bank balance, difference preview, and reconciliation history.
struct AccountReconciliationSheet: View {
    @Environment(MoneyStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @Environment(\.locale) private var locale

    let cardID: Card.ID
    @AppStorage("today.checkedAccounts") private var checks = Data()
    @State private var baseline: Money?
    @State private var changed = false
    @State private var actualInput: Decimal?
    @State private var note: String = ""
    @State private var failed = false
    @State private var savedTicks = 0
    @State private var isSaving = false
    @FocusState private var amountFocused: Bool
    @FocusState private var noteFocused: Bool

    @AppStorage("today.maskBalances") private var masked = false
    @State private var preview = ""
    @State private var confirming = false
    @State private var reviewRevision = 0

    private func save() {
        guard !isSaving, let actualMoney, let baseline else { return }
        isSaving = true
        if store.reconcileAccount(cardID: cardID, actualBalance: actualMoney, note: note, expectedRecorded: baseline) {
            checks = store.recordCheck(cardID, in: checks)
            savedTicks += 1
            dismiss()
        } else {
            isSaving = false
            if recorded != baseline {
                self.baseline = recorded
                actualInput = nil
                changed = true
            } else {
                failed = true
            }
        }
    }

    private var card: Card? { store.card(id: cardID) }
    private var recorded: Money {
        guard let card else { return .zero(store.currencyCode) }
        return store.balance(of: card)
    }

    private var actualMoney: Money? {
        guard let card, let actualInput else { return nil }
        return Money.checked(major: actualInput, currencyCode: card.currencyCode)
    }

    private var difference: Money? {
        guard let actualMoney else { return nil }
        let (delta, overflow) = actualMoney.minorUnits.subtractingReportingOverflow(recorded.minorUnits)
        guard !overflow else { return nil }
        return Money(minorUnits: delta, currencyCode: recorded.currencyCode)
    }

    private var history: [BalanceAdjustment] {
        (card?.balanceAdjustments ?? []).sorted { $0.date > $1.date }
    }

    var body: some View {
        FinanceRevealGate { editor }
    }

    private var editor: some View {
        NavigationStack {
            Form {
                Section {
                    HStack {
                        Text("Recorded balance")
                            .foregroundStyle(Palette.iron)
                        Spacer()
                        Text(recorded.formatted(locale: locale))
                            .font(.rowValue)
                            .monospacedDigit()
                    }

                    TextField("Actual balance", value: $actualInput, format: .number)
                        .keyboardType(CurrencyKeyboard.type(for: card?.currencyCode ?? store.currencyCode, allowsNegative: true))
                        .focused($amountFocused)

                    TextField("Note (optional)", text: $note)
                        .limitLength($note, to: TextLimit.name)
                        .focused($noteFocused)
                        .submitLabel(.done)
                } header: {
                    Text(card?.name ?? "")
                } footer: {
                    Text("Reconciliation creates a dated balance correction outside income and expense totals. Earlier transactions stay unchanged.")
                }

                if let diff = difference {
                    Section("Difference preview") {
                        HStack {
                            Text(diff.minorUnits == 0 ? "Matches recorded balance" : "Adjustment")
                                .foregroundStyle(Palette.iron)
                            Spacer()
                            if diff.minorUnits != 0 {
                                let sign = diff.minorUnits > 0 ? "+" : ""
                                Text("\(sign)\(diff.formatted(locale: locale))")
                                    .font(.rowValue)
                                    .foregroundStyle(diff.minorUnits > 0 ? Palette.ok : Palette.careText)
                                    .monospacedDigit()
                            } else {
                                Image.app("checkmark.circle.fill")
                                    .foregroundStyle(Palette.ok)
                            }
                        }
                    }
                }

                if !history.isEmpty {
                    Section("Reconciliation history") {
                        ForEach(Array(history.enumerated()), id: \.offset) { _, entry in
                            HStack(alignment: .firstTextBaseline) {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(entry.date.formatted(.dateTime.day().month(.abbreviated).year().locale(locale)))
                                        .font(.rowTitle)
                                    if let entryNote = entry.note, !entryNote.isEmpty {
                                        Text(entryNote)
                                            .font(.rowDetail)
                                            .foregroundStyle(Palette.iron)
                                    }
                                }
                                Spacer()
                                let sign = entry.delta.minorUnits > 0 ? "+" : ""
                                Text("\(sign)\(entry.delta.formatted(locale: locale))")
                                    .font(.rowValue)
                                    .foregroundStyle(entry.delta.minorUnits >= 0 ? Palette.ok : Palette.careText)
                                    .monospacedDigit()
                            }
                        }
                    }
                }
            }
            .koppiScrollSurface(.modalForm())
            .navigationTitle("Reconcile account")
            .toolbarTitleDisplayMode(.inline)
            .keyboardDoneButton { amountFocused = false; noteFocused = false }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel", role: .cancel) { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    ConfirmToolbarButton("Review") {
                        guard let actualMoney, let baseline else { return }
                        store.refreshTransactionClock()
                        guard recorded == baseline else {
                            self.baseline = recorded
                            actualInput = nil
                            changed = true
                            return
                        }
                        if actualMoney == baseline { save(); return }
                        guard let next = store.reconciliationPreview(cardID: cardID, target: actualMoney, baseline: baseline) else {
                            failed = true
                            return
                        }
                        func amount(_ units: Int) -> String {
                            Money(minorUnits: units, currencyCode: store.currencyCode).formatted(locale: locale)
                        }
                        preview = "\(baseline.formatted(locale: locale)) → \(actualMoney.formatted(locale: locale))"
                        if !masked {
                            let label = AppLanguage.localized("Today", locale: locale)
                            preview += "\n\(label): \(amount(store.allowance.remainingToday)) → \(amount(next.remainingToday))"
                        }
                        reviewRevision = store.revision
                        confirming = true
                    }
                    .disabled(actualMoney == nil || difference == nil || store.isWriteBlocked || store.sharing.isActive || isSaving)
                }
            }
            .onAppear {
                if baseline == nil { baseline = recorded }
            }
            .alert("Confirm adjustment", isPresented: $confirming) {
                Button("Cancel", role: .cancel) {}
                Button("Confirm") {
                    guard reviewRevision == store.revision else {
                        baseline = recorded
                        actualInput = nil
                        changed = true
                        return
                    }
                    save()
                }
            } message: {
                Text(verbatim: preview)
            }
            .alert("Balance changed", isPresented: $changed) {
                Button("OK", role: .cancel) {}
            } message: {
                Text("Review the updated balance and enter the actual amount again.")
            }
            .haptic(.success, trigger: savedTicks)
        }
        .alert("Couldn't reconcile account", isPresented: $failed) {
            Button("OK", role: .cancel) {}
        } message: {
            Text("Check the amount and exchange rates, then try again.")
        }
    }
}
