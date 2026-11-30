import SwiftUI

/// The card is the form: the balance is typed straight onto it.
struct CardStep: View {
    @Bindable var model: OnboardingModel
    @State private var isCurrencyPickerShown = false
    @Environment(\.locale) private var locale

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            StepHeader(title: "What's on your main card?", subtitle: "Rough is fine. You can add more cards later.")
            cardFace
            bankChips
            Spacer(minLength: 8)
            Keypad(allowsDecimal: model.balance.fractionDigits > 0, showsOperators: false) { key in
                _ = model.balance.press(key)
            }
        }
        .padding(.horizontal)
        .padding(.top, 8)
        .padding(.bottom, 8)
        .haptic(.impact(weight: .light, intensity: 0.6), trigger: model.balance)
        .sheet(isPresented: $isCurrencyPickerShown) {
            NavigationStack {
                Form {
                    CurrencyPicker(currencyCode: $model.currencyCode)
                }
                .navigationTitle("Currency")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Done", systemImage: "checkmark") { isCurrencyPickerShown = false }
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
                        .background(Palette.paper.opacity(0.55), in: .rect(cornerRadius: Metrics.chipRadius))
                        .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(Text("Currency: \(currencyName). Change"))
            }
            Spacer(minLength: 16)
            Text(model.formatted(model.balance.minorUnits, locale: locale))
                .font(.entryAmount)
                .lineLimit(1)
                .minimumScaleFactor(0.4)
                .opacity(model.balance.isEmpty ? 0.4 : 1)
                .contentTransition(.numericText())
                .animation(.appSnappy, value: model.balance)
            Text("Balance now")
                .font(.caption)
                .opacity(0.8)
        }
        .foregroundStyle(model.cardTint.foreground)
        .padding(20)
        .frame(maxWidth: .infinity, minHeight: 190, alignment: .leading)
        .background(model.cardTint.background, in: .rect(cornerRadius: Metrics.cardRadius))
        .shadow(color: Palette.obsidian.opacity(0.16), radius: 15, y: 8)
        .animation(.appSmooth, value: model.cardTint)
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
        .haptic(.selection, trigger: model.cardName)
    }

    private var currencyName: String {
        locale.localizedString(forCurrencyCode: model.currencyCode) ?? model.currencyCode
    }
}
