import SwiftUI

/// The aha moment, done for real: one tap logs a payment and the daily number drops.
/// The mic opens the real voice entry, so the main feature is tried in the first minute.
struct FirstPaymentStep: View {
    let model: OnboardingModel
    @Environment(MoneyStore.self) private var store
    @Environment(\.locale) private var locale
    @State private var isVoiceShown = false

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
                    .buttonStyle(.pressable)
                    Text("Or say your own")
                        .font(.rowDetail)
                        .foregroundStyle(.secondary)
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
        .haptic(.success, trigger: model.firstPayment)
        .sheet(isPresented: $isVoiceShown) {
            VoiceEntrySheet { }
        }
    }

    private var leftToday: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("Left today")
                .font(.rowDetail)
                .foregroundStyle(.secondary)
            Text(Money(minorUnits: store.allowance.remainingToday, currencyCode: store.currencyCode).formatted(locale: locale, showsFraction: false))
                .font(.entryAmount)
                .lineLimit(1)
                .minimumScaleFactor(0.4)
                .foregroundStyle(model.firstPayment == nil ? Palette.ink : Palette.violetText)
                .rollingNumber(store.allowance.remainingToday)
            if let payment = model.firstPayment {
                Divider()
                    .padding(.vertical, 6)
                HStack(spacing: 12) {
                    Image(systemName: payment.category.systemImage)
                        .font(.rowTitle)
                        .foregroundStyle(Palette.violetText)
                        .frame(width: 36, height: 36)
                        .background(Palette.lavender, in: .rect(cornerRadius: Metrics.chipRadius))
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(payment.note)
                            .font(.rowTitle)
                        Text("\(model.cardName) · now")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer(minLength: 8)
                    Text("−\(model.formatted(payment.amount, locale: locale))")
                        .font(.rowValue)
                }
                .transition(.appRise)
                .accessibilityElement(children: .combine)
            }
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Palette.paper, in: .rect(cornerRadius: Metrics.cardRadius))
        .animation(.appCard, value: model.firstPayment)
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
        .buttonStyle(.pressable)
        .accessibilityLabel(Text("Log \(example.note), \(model.formatted(example.amount, locale: locale))"))
        .accessibilityAddTraits(isLogged ? .isSelected : [])
    }
}
