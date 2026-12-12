import SwiftUI

/// Real amounts only: tapping a bill opens a keypad. The card on top is your money
/// as one bar, and each bill you add carves its own red segment out of it, so the cost
/// of each bill is visible as it's added and the violet rest is what's free.
///
/// Motion: the card from Payday opens into this money card (`OnboardingHero.money`);
/// the reveal picks it up next and divides it into days.
struct BillsStep: View {
    let model: OnboardingModel
    @State private var editing: BillDraft?
    @Environment(\.locale) private var locale
    @Environment(\.heroNamespace) private var heroes

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                StepHeader(
                    title: "Bills before payday",
                    subtitle: "Only what leaves before \(model.nextPayday.formatted(.dateTime.day().month(.abbreviated).locale(locale))). Real amounts, no guesses."
                )
                leftStrip
                if !model.bills.isEmpty {
                    billList
                        .transition(.appRise)
                }
                addChips
            }
            .padding(.horizontal)
            .padding(.top, 8)
            .padding(.bottom, 24)
        }
        .scrollBounceBehavior(.basedOnSize)
        .softTopEdge()
        .animation(.appCard, value: model.bills)
        .haptic(.impact(weight: .light), trigger: model.bills.count)
        .sheet(item: $editing) { draft in
            BillEditorSheet(draft: draft, model: model)
        }
    }

    private var leftStrip: some View {
        MoneyAllocationCard(
            caption: AppLanguage.localized("\(AppLanguage.localized("Available for spending", locale: locale)) \(model.formatted(model.available, locale: locale)) − bills", locale: locale),
            balance: model.available,
            bills: model.previewBills,
            days: model.daysToPayday,
            format: { model.formatted($0, locale: locale) },
            hero: heroes?.hero(OnboardingHero.money)
        )
    }

    private var billList: some View {
        VStack(spacing: 0) {
            ForEach(model.bills) { bill in
                Button {
                    editing = bill
                } label: {
                    HStack(spacing: 12) {
                        CategoryIcon(systemImage: bill.preset.systemImage)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(AppLanguage.localized(bill.preset.title, locale: locale))
                                .font(.rowTitle)
                                .foregroundStyle(Palette.ink)
                            Text(bill.dueDate, format: .dateTime.weekday(.abbreviated).day().month(.abbreviated))
                                .font(.caption)
                                .foregroundStyle(Palette.iron)
                        }
                        Spacer(minLength: 8)
                        Text(model.formatted(bill.amount, locale: locale))
                            .font(.rowValue)
                            .foregroundStyle(Palette.ink)
                    }
                    .frame(minHeight: 60)
                    .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityHint(Text("Change or remove"))
                if bill.id != model.bills.last?.id {
                    Divider()
                        .padding(.leading, 48)
                }
            }
        }
        .padding(.horizontal, 14)
        .background(Palette.paper, in: .rect(cornerRadius: Metrics.cardRadius))
    }

    private var addChips: some View {
        ScrollView(.horizontal) {
            HStack(spacing: 8) {
                ForEach(model.presetsNotAdded) { preset in
                    Button {
                        editing = model.draft(for: preset)
                    } label: {
                        Label {
                            Text(AppLanguage.localized(preset.title, locale: locale))
                        } icon: {
                            Image.app("plus")
                        }
                        .font(.rowDetail.weight(.semibold))
                        .foregroundStyle(Palette.violetText)
                        .padding(.horizontal, 12)
                        .frame(minHeight: Metrics.minTapTarget - 8)
                        .background(Palette.lavender, in: .capsule)
                        .frame(minWidth: Metrics.minTapTarget, minHeight: Metrics.minTapTarget)
                        .contentShape(.rect)
                    }
                    .buttonStyle(.pressableAction)
                    .accessibilityLabel(Text("Add \(Text(preset.title))"))
                }
            }
        }
        .scrollIndicators(.hidden)
        .scrollEdgeFade()
    }
}

/// Amount and due date for one bill.
struct BillEditorSheet: View {
    @Environment(\.locale) private var locale
    let model: OnboardingModel
    @State private var draft: BillDraft
    @State private var input: AmountInput
    @Environment(\.dismiss) private var dismiss

    init(draft: BillDraft, model: OnboardingModel) {
        self.model = model
        _draft = State(initialValue: draft)
        _input = State(initialValue: draft.amount > 0
            ? AmountInput(money: model.money(draft.amount))
            : AmountInput(fractionDigits: CurrencyInfo.fractionDigits(for: model.currencyCode)))
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 16) {
                AmountDisplay(input: input, currencyCode: model.currencyCode, kind: .moneyOut)
                    .frame(maxHeight: .infinity)
                DatePicker("Due", selection: $draft.dueDate, in: model.today...model.lastDayBeforePayday, displayedComponents: .date)
                    .font(.rowTitle)
                    .padding(.horizontal, 4)
                Keypad(allowsDecimal: input.fractionDigits > 0, showsOperators: false) { key in
                    _ = input.press(key)
                }
            }
            .padding()
            .navigationTitle(Text(AppLanguage.localized(draft.preset.title, locale: locale)))
            .toolbarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel", systemImage: "xmark") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    ConfirmToolbarButton("Save", systemImage: "checkmark", action: save)
                        .disabled(input.isEmpty)
                }
                if model.isAdded(draft) {
                    ToolbarItem(placement: .bottomBar) {
                        Button("Remove bill", role: .destructive) {
                            model.remove(draft)
                            dismiss()
                        }
                    }
                }
            }
            .haptic(.impact(weight: .light, intensity: 0.6), trigger: input)
        }
    }

    private func save() {
        draft.amount = input.minorUnits
        model.save(draft)
        dismiss()
    }
}
