import SwiftUI

/// The aha moment, done for real: one tap logs a payment and the daily number drops.
/// The mic opens the real voice entry, so the main feature is tried in the first minute.
///
/// Motion: today's number is the reveal's figure card, carried over
/// (`OnboardingHero.figure`), so the payment visibly lands on the number you were just
/// given: the digits roll down, the bar shortens and the payment row rises in.
struct FirstPaymentStep: View {
    let model: OnboardingModel
    @Environment(MoneyStore.self) private var store
    @Environment(\.locale) private var locale
    @Environment(\.heroNamespace) private var heroes
    @State private var isVoiceShown = false
    @State private var voiceExistingIDs: Set<Payment.ID> = []

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                StepHeader(title: "Now spend some of it", subtitle: "Say it the way you'd tell a friend. Tap one to try.")
                leftToday
                VStack(spacing: 8) {
                    ForEach(model.examples) { example in
                        exampleButton(example)
                    }
                }
                VStack(spacing: 10) {
                    Button {
                        voiceExistingIDs = Set(store.payments.map(\.id))
                        isVoiceShown = true
                    } label: {
                        Label("Say your own", systemImage: "mic.fill")
                            .labelStyle(.iconOnly)
                            .font(.heroSymbol)
                            .foregroundStyle(Palette.inkInverse)
                            .frame(width: 76, height: 76)
                            .background(Palette.ink, in: .circle)
                            .padding(8)
                            .background(Palette.lavender, in: .circle)
                    }
                    .buttonStyle(.pressableAction)
                    Text("Or say your own")
                        .font(.rowDetail)
                        .foregroundStyle(Palette.iron)
                }
                .frame(maxWidth: .infinity)
                .padding(.top, 8)
            }
            .padding(.horizontal)
            .padding(.top, 8)
            .padding(.bottom, 24)
        }
        .scrollBounceBehavior(.basedOnSize)
        .softTopEdge()
        .haptic(.success, trigger: model.firstPayment) { _, new in new != nil }
        .sheet(isPresented: $isVoiceShown) {
            VoiceEntrySheet {
                withAnimation(.appCard) { model.recordSpokenPayments(in: store, excluding: voiceExistingIDs) }
            }
        }
    }

    private var leftToday: some View {
        VStack(alignment: .leading, spacing: 4) {
            OnboardingFigure(
                title: Text("You can spend today"),
                amount: Money(minorUnits: store.allowance.remainingToday, currencyCode: store.currencyCode).formatted(locale: locale),
                value: store.allowance.remainingToday,
                progress: store.allowance.ringProgress
            )
            .animation(.appSmooth, value: store.allowance.remainingToday)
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
            ForEach(model.spokenFirstPayments) { payment in
                Divider()
                    .padding(.vertical, 6)
                HStack(spacing: 12) {
                    CategoryIcon(systemImage: payment.category.systemImage)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(payment.note.isEmpty ? AppLanguage.localized(payment.category.title, locale: locale) : payment.note)
                            .font(.rowTitle)
                        Text("\(store.card(id: payment.cardID)?.name ?? model.cardName) · now")
                            .font(.caption)
                            .foregroundStyle(Palette.iron)
                    }
                    Spacer(minLength: 8)
                    Text((payment.kind == .moneyIn ? "+" : "−") + payment.amount.formatted(locale: locale))
                        .font(.rowValue)
                        .foregroundStyle(payment.kind == .moneyIn ? Palette.ok : Palette.ink)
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
        .animation(.appCard, value: model.spokenFirstPayments)
    }

    private func exampleButton(_ example: ExamplePayment) -> some View {
        let isLogged = model.firstPayment == example
        return Button {
            withAnimation(.appCard) { model.logExample(example, in: store) }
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
        .buttonStyle(.pressableAction)
        .accessibilityLabel(Text("Log \(example.note), \(model.formatted(example.amount, locale: locale))"))
        .accessibilityAddTraits(isLogged ? .isSelected : [])
    }
}
