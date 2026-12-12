import SwiftUI

/// The card is the form: the balance is typed straight onto it.
///
/// Motion: the card is Welcome's top card, flown down (`OnboardingHero.money`).
/// Behind it, Today's "To spend" card rises into place so the stack you'll see on
/// Today is assembled here, its total rolling as you type. Once per onboarding.
struct CardStep: View {
    @Bindable var model: OnboardingModel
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
                    StepHeader(title: "What's on your main card?")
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
                Text("Rough is fine. You can add more cards later.")
                    .font(.rowDetail)
                    .foregroundStyle(Palette.iron)
            }
        }
        .scrollBounceBehavior(.basedOnSize)
        .padding(.horizontal)
        .padding(.bottom, 8)
        .haptic(.impact(weight: .light, intensity: 0.6), trigger: model.balance)
        .task {
            guard !isStacked else { return }
            guard model.isFirstVisit(.card), !reduceMotion else {
                isStacked = true
                return
            }
            // Rises as your card finishes landing: the stack builds itself, top down.
            await Animation.appCard.delay(0.25).run { isStacked = true }
        }
        .sheet(isPresented: $isCurrencyPickerShown) {
            NavigationStack {
                Form {
                    CurrencyPicker(currencyCode: $model.currencyCode)
                }
                .navigationTitle("Currency")
                .toolbarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .confirmationAction) {
                        ConfirmToolbarButton("Done", systemImage: "checkmark") { isCurrencyPickerShown = false }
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
            Text("All cards")
                .font(.medeo(15, weight: .semibold, relativeTo: .subheadline))
            Spacer(minLength: 8)
            Text(model.formatted(model.balance.minorUnits, locale: locale))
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
                ForEach(model.banks) { bank in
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
