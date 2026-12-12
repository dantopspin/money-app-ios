import SwiftUI

/// The card is the form: the balance is typed straight onto it.
///
/// Motion: the card is Welcome's top card, flown down (`OnboardingHero.money`).
/// Behind it, Today's "To spend" card rises into place so the stack you'll see on
/// Today is assembled here, its total rolling as you type. Once per onboarding.
struct CardStep: View {
    @Bindable var model: OnboardingModel
    @Environment(PurchaseManager.self) private var purchases
    @State private var showAccounts = false
    @State private var confirmCurrencyReset = false
    @State private var pendingCurrency = ""
    @State private var isCurrencyPickerShown = false
    /// The To spend card has risen behind yours.
    @State private var isStacked = false
    @Environment(\.locale) private var locale
    @Environment(\.heroNamespace) private var heroes
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// How much of the All cards card shows above yours: its name and total.
    private let peek: CGFloat = 26

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 10) {
                Group {
                    StepHeader(title: "How much is on your card or in cash?")
                    ZStack(alignment: .top) {
                        allCardsBehind
                        cardFace
                            .hero(heroes?.hero(OnboardingHero.money))
                            .padding(.top, peek)
                    }
                    bankChips
                }
                Keypad(allowsDecimal: model.balance.fractionDigits > 0, showsOperators: false, compact: true) { key in
                    _ = model.balance.press(key)
                }
                Button { showAccounts = true } label: {
                    Label("Accounts and reserve", systemImage: "slider.horizontal.3")
                        .frame(maxWidth: .infinity, minHeight: Metrics.minTapTarget)
                }
                if model.reserve > model.spendableCash {
                    Text("Reserve exceeds available funds").foregroundStyle(Palette.over)
                }
                Group {
                    if !model.includePrimary && !model.additional.contains(where: \.isSpendable) {
                        Text("No account funds your daily budget. Choose one in Accounts and reserve.")
                    } else {
                        Text("Rough is fine. You can add more cards later.")
                    }
                }
                    .font(.rowDetail)
                    .foregroundStyle(Palette.iron)
            }
        }
        .scrollBounceBehavior(.basedOnSize)
        .padding(.horizontal)
        .padding(.bottom, 8)
        .task {
            guard !isStacked else { return }
            guard model.isFirstVisit(.card), !reduceMotion else {
                isStacked = true
                return
            }
            // Rises as your card finishes landing: the stack builds itself, top down.
            await Animation.appCard.delay(0.25).run { isStacked = true }
        }
        .sheet(isPresented: $showAccounts) {
            SetupAccounts(model: model, isPro: purchases.isPro)
        }
        .sheet(isPresented: $isCurrencyPickerShown) {
            NavigationStack {
                Form {
                    CurrencyPicker(currencyCode: $pendingCurrency)
                }
                .confirmationDialog("Changing currency clears the amounts, accounts and bills entered during setup.", isPresented: $confirmCurrencyReset, titleVisibility: .visible) {
                    Button("Change currency", role: .destructive) {
                        model.currencyCode = pendingCurrency
                        isCurrencyPickerShown = false
                    }
                    Button("Cancel", role: .cancel) {}
                }
                .navigationTitle("Currency")
                .toolbarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .confirmationAction) {
                        ConfirmToolbarButton("Done", systemImage: "checkmark") {
                            let hasAmounts = model.hasEnteredBalance || !model.additional.isEmpty || model.reserve > 0 || !model.bills.isEmpty
                            if pendingCurrency != model.currencyCode && hasAmounts {
                                confirmCurrencyReset = true
                            } else {
                                model.currencyCode = pendingCurrency
                                isCurrencyPickerShown = false
                            }
                        }
                    }
                }
            }
        }
    }

    private var cardFace: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(model.cardName)
                    .font(.rowTitle)
                    .lineLimit(1)
                Spacer()
                Button {
                    pendingCurrency = model.currencyCode
                    isCurrencyPickerShown = true
                } label: {
                    Text(model.currencyCode)
                        .font(.caption)
                        .padding(.horizontal, 10)
                        .frame(minHeight: 30)
                        .background(model.cardTint.foreground.opacity(0.14), in: .rect(cornerRadius: Metrics.chipRadius))
                        .frame(minWidth: Metrics.minTapTarget, minHeight: Metrics.minTapTarget)
                        .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(Text("Currency: \(currencyName). Change"))
            }
            Spacer(minLength: 0)
            Text(model.formatted(model.balance.minorUnits, locale: locale))
                .font(.entryAmount)
                .tracking(-1.0)
                .lineLimit(1)
                .minimumScaleFactor(0.5)
                .opacity(model.balance.isEmpty ? 0.6 : 1)
                .contentTransition(reduceMotion ? .opacity : .numericText())
                .animation(reduceMotion ? nil : .appSnappy, value: model.balance)
            Text("Balance now")
                .font(.caption)
        }
        .foregroundStyle(model.cardTint.foreground)
        .padding(.horizontal, 20)
        .padding(.vertical, 10)
        .frame(maxWidth: .infinity, minHeight: 150, alignment: .leading)
        .modifier(CardSurfaceStyle(tint: model.cardTint))
        .animation(.appSmooth, value: model.cardTint)
    }

    /// Today's top card, peeking above yours: same ink card, same total.
    private var allCardsBehind: some View {
        HStack(alignment: .firstTextBaseline) {
            Text("Available for spending")
                .font(.medeo(15, weight: .semibold, relativeTo: .subheadline))
            Spacer(minLength: 8)
            Text(model.formatted(model.available, locale: locale))
                .font(.medeo(15, weight: .semibold, relativeTo: .subheadline))
                .monospacedDigit()
                .contentTransition(reduceMotion ? .opacity : .numericText())
                .animation(reduceMotion ? nil : .appSnappy, value: model.balance)
        }
        .lineLimit(1)
        .foregroundStyle(Card.Tint.ink.foreground)
        .padding(.horizontal, 20)
        .padding(.top, 7)
        .frame(maxWidth: .infinity, minHeight: 80, alignment: .top)
        .modifier(CardSurfaceStyle(tint: .ink))
        .offset(y: isStacked ? 0 : peek)
        .opacity(isStacked ? 1 : 0)
        .accessibilityHidden(true)
    }

    private var bankChips: some View {
        ScrollView(.horizontal) {
            HStack(spacing: 8) {
                // Surface cash alongside the first bank without changing the default selection.
                let cash = AppLanguage.localized("Cash", locale: locale)
                let options = model.banks.filter { $0.name == cash } + model.banks.filter { $0.name != cash }
                ForEach(options) { bank in
                    OnboardingChip(title: Text(bank.name), isOn: model.cardName == bank.name) {
                        withAnimation(.appSnappy) { model.pickBank(bank) }
                    }
                }
            }
        }
        .scrollIndicators(.hidden)
        .scrollEdgeFade()
        .haptic(.selection, trigger: model.cardName)
    }

    private var currencyName: String {
        locale.localizedString(forCurrencyCode: model.currencyCode) ?? model.currencyCode
    }
}

private struct SetupAccounts: View {
    @Bindable var model: OnboardingModel
    let isPro: Bool
    @Environment(\.dismiss) private var dismiss
    @Environment(\.locale) private var locale
    @State private var editor: Entry?

    private enum Entry: Identifiable {
        case account(Card), reserve
        var id: String {
            switch self {
            case .reserve: "reserve"
            case .account(let card): card.id.uuidString
            }
        }
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Card name", text: $model.cardName)
                        .onChange(of: model.cardName) { _, _ in model.markCardNamed() }
                    Toggle("Money I live on", isOn: $model.includePrimary)
                    ForEach(model.additional) { card in
                        Button { editor = .account(card) } label: {
                            LabeledContent(card.name, value: model.formatted(card.openingBalance, locale: locale))
                        }
                    }
                    .onDelete { model.additional.remove(atOffsets: $0) }
                    if PurchaseManager.canCreateCard(existingCount: model.additional.count + 1, isPro: isPro) {
                        Menu("Add account") {
                            Button("Cash") { add("Cash", spendable: true) }
                            Button("Card") { add("Card", spendable: true) }
                            Button("Savings") { add("Savings", spendable: false) }
                            Button("Business") { add("Business", spendable: false) }
                        }
                    } else if !isPro {
                        Text("Free includes 2 cards. Get Pro to add more.")
                            .font(.rowDetail)
                            .foregroundStyle(Palette.iron)
                    }
                } footer: {
                    Text("Only include money you can spend. Add other currencies later in Settings.")
                }
                Section {
                    Button { editor = .reserve } label: {
                        LabeledContent("Reserve", value: model.formatted(model.reserve, locale: locale))
                    }
                    LabeledContent("Available for spending", value: model.formatted(model.available, locale: locale))
                    if model.available < 0 {
                        Text("Reserve exceeds available funds").foregroundStyle(Palette.over)
                    }
                } footer: {
                    Text("Keep this amount untouched this cycle. Leave out bills you will enter next.")
                }
            }
            .navigationTitle("Accounts and reserve")
            .toolbarTitleDisplayMode(.inline)
            .toolbar {
                Button("Done") { dismiss() }
            }
            .sheet(item: $editor) { entry in
                switch entry {
                case .account(let card):
                    SetupAmount(model: model, card: card)
                case .reserve:
                    SetupAmount(model: model, card: nil)
                }
            }
        }
    }

    private func add(_ title: LocalizedStringResource, spendable: Bool) {
        editor = .account(Card(name: AppLanguage.localized(title, locale: locale), currencyCode: model.currencyCode,
                               tint: spendable ? .mint : .ocean, openingBalance: 0, isSpendable: spendable))
    }
}

private struct SetupAmount: View {
    let model: OnboardingModel
    @State private var card: Card?
    @State private var input: AmountInput
    @Environment(\.locale) private var locale
    @Environment(\.dismiss) private var dismiss

    init(model: OnboardingModel, card: Card?) {
        self.model = model
        _card = State(initialValue: card)
        _input = State(initialValue: AmountInput(money: model.money(card?.openingBalance ?? model.reserve)))
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    if let binding = Binding($card) {
                        TextField("Card name", text: binding.name).textFieldStyle(.roundedBorder)
                        Toggle("Money I live on", isOn: binding.isSpendable)
                    } else {
                        Text("Reserve")
                    }
                    Text(model.formatted(input.minorUnits, locale: locale))
                        .font(.screenValue).lineLimit(1).minimumScaleFactor(0.5)
                    Keypad(allowsDecimal: input.fractionDigits > 0, showsOperators: false, compact: true) {
                        _ = input.press($0)
                    }
                }
                .padding()
            }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        if var card {
                            card.openingBalance = input.minorUnits
                            if let index = model.additional.firstIndex(where: { $0.id == card.id }) {
                                model.additional[index] = card
                            } else {
                                model.additional.append(card)
                            }
                        } else {
                            model.reserve = input.minorUnits
                        }
                        dismiss()
                    }
                    .disabled(card?.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == true)
                }
            }
        }
    }
}
