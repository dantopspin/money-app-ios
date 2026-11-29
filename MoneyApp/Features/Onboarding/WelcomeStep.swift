import SwiftUI

/// Promise on the first screen: "See what you can spend today."
struct WelcomeStep: View {
    @Bindable var model: OnboardingModel
    @State private var ringProgress = 0.0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ScrollView {
            VStack(spacing: 28) {
                ZStack {
                    Circle()
                        .stroke(Palette.lavender, lineWidth: Metrics.ringLineWidth)
                    Circle()
                        .trim(from: 0, to: ringProgress)
                        .stroke(Palette.violet, style: StrokeStyle(lineWidth: Metrics.ringLineWidth, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                    Image(systemName: "sparkles")
                        .font(.system(.largeTitle))
                        .foregroundStyle(Palette.violetText)
                        .accessibilityHidden(true)
                }
                .frame(maxWidth: 220)
                .aspectRatio(1, contentMode: .fit)
                .padding(.top, 32)

                VStack(spacing: 12) {
                    // The questions the one number answers, typed one by one.
                    TypewriterText(lines: [
                        "How much can I spend today?",
                        "Is rent already covered?",
                        "Can I afford dinner out?",
                        "Will it last till payday?",
                    ])
                    .frame(maxWidth: .infinity)

                    Text("See what you can spend today.")
                        .font(.questionTitle)
                    .lineHeight(.multiple(factor: 1.1))
                        .multilineTextAlignment(.center)
                        .accessibilityAddTraits(.isHeader)
                    Text("Your bills are counted before they happen, so one number tells you what's safe to spend.")
                        .font(.rowDetail)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                }
                .padding(.horizontal, 24)

                CurrencyPickerRow(currencyCode: $model.currencyCode)
                    .padding(.horizontal)
            }
            .frame(maxWidth: .infinity)
        }
        .scrollBounceBehavior(.basedOnSize)
        .task {
            if reduceMotion {
                ringProgress = 0.72
            } else {
                withAnimation(.appHero.delay(0.1)) {
                    ringProgress = 0.72
                }
            }
        }
    }
}
