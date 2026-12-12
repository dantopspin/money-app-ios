import SwiftUI

/// Self-contained practice. No writes, permission prompts or access to the user's history.
struct FirstPaymentStep: View {
    let model: OnboardingModel
    @Environment(\.locale) private var locale
    @Environment(\.heroNamespace) private var heroes
    private var preview: DailyAllowance {
        let base = model.allowance
        return DailyAllowance(dailyAmount: base.dailyAmount, spentToday: model.firstPayment?.amount ?? 0,
                              daysLeft: base.daysLeft, tomorrowAmount: nil)
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                StepHeader(title: "Try an expense", subtitle: "Tap an example. Nothing will be saved.")
                leftToday
                VStack(spacing: 8) {
                    ForEach(model.examples) { example in
                        exampleButton(example)
                    }
                }
            }
            .padding(.horizontal)
            .padding(.top, 8)
            .padding(.bottom, 24)
        }
        .scrollBounceBehavior(.basedOnSize)
        .softTopEdge()
        .haptic(.success, trigger: model.firstPayment) { _, new in new != nil }
    }

    private var leftToday: some View {
        let preview = self.preview
        return VStack(alignment: .leading, spacing: 4) {
            OnboardingFigure(
                title: Text("You can spend today"),
                amount: Money(minorUnits: preview.remainingToday, currencyCode: model.currencyCode).formatted(locale: locale),
                value: preview.remainingToday,
                progress: preview.ringProgress
            )
            .animation(.appSmooth, value: preview.remainingToday)
            if let payment = model.firstPayment {
                Divider()
                    .padding(.vertical, 6)
                HStack(spacing: 12) {
                    CategoryIcon(systemImage: payment.category.systemImage)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(payment.note)
                            .font(.rowTitle)
                        Text("\(model.cardName) · now")
                            .font(.caption)
                            .foregroundStyle(Palette.iron)
                    }
                    Spacer(minLength: 8)
                    Text("−\(model.formatted(payment.amount, locale: locale))")
                        .font(.rowValue)
                }
                .transition(.appRise)
                .accessibilityElement(children: .combine)
            }
        }
        .padding(20)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Palette.paper, in: .rect(cornerRadius: Metrics.cardRadius))
        .hero(heroes?.hero(OnboardingHero.figure))
        .animation(.appCard, value: model.firstPayment)
    }

    private func exampleButton(_ example: ExamplePayment) -> some View {
        let isLogged = model.firstPayment == example
        return Button {
            withAnimation(.appCard) { model.logExample(example) }
        } label: {
            Text("“\(example.note) \(model.formatted(example.amount, locale: locale))”")
                .font(.rowTitle)
                .italic()
                .foregroundStyle(isLogged ? Palette.violetText : Palette.ink)
                .frame(maxWidth: .infinity, minHeight: 50, alignment: .leading)
                .padding(.horizontal, 16)
                .background(isLogged ? Palette.lavender : Palette.paper, in: .rect(cornerRadius: Metrics.tileRadius))
                .contentShape(.rect(cornerRadius: Metrics.tileRadius))
        }
        .buttonStyle(PressableButtonStyle(pressedScale: 0.96, emitsHaptic: false))
        .accessibilityLabel(Text("\(example.note), \(model.formatted(example.amount, locale: locale))"))
        .accessibilityAddTraits(isLogged ? .isSelected : [])
    }
}
