import SwiftUI

struct MoneyNowStep: View {
    @Bindable var model: OnboardingModel

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 8) {
                Text("How much money do you have until payday?")
                    .font(.questionTitle)
                    .lineHeight(.multiple(factor: 1.1))
                    .accessibilityAddTraits(.isHeader)
                    .fixedSize(horizontal: false, vertical: true)
                Text("Everything in your accounts right now. A rough number is fine.")
                    .font(.rowDetail)
                    .foregroundStyle(.secondary)
            }

            Spacer(minLength: 8)

            AmountDisplay(input: model.moneyNow, currencyCode: model.currencyCode, kind: .moneyOut)

            Spacer(minLength: 8)

            Keypad(allowsDecimal: model.moneyNow.fractionDigits > 0, showsOperators: false) { key in
                _ = model.moneyNow.press(key)
            }
        }
        .padding(.horizontal)
        .padding(.top, 12)
        .padding(.bottom, 8)
        .haptic(.impact(weight: .light, intensity: 0.6), trigger: model.moneyNow)
    }
}
