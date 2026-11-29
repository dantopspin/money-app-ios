import SwiftUI

/// "You can spend £53 a day", in huge type with a full ring.
struct ResultStep: View {
    let model: OnboardingModel
    @Environment(\.locale) private var locale
    @State private var isShown = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ScrollView {
            VStack(spacing: 24) {
                if model.billsExceedMoney {
                    ContentUnavailableView {
                        Label("Your bills are more than your money.", systemImage: "exclamationmark.triangle")
                    } description: {
                        Text("Let's fix that. Check the money you have or the bills you picked.")
                    } actions: {
                        Button("Change my answers", action: model.changeAnswers)
                            .buttonStyle(.glassProminent)
                    }
                } else {
                    Text("Your plan is ready")
                        .font(.rowDetail)
                        .foregroundStyle(.secondary)
                        .padding(.top, 24)

                    ZStack {
                        Circle()
                            .stroke(Palette.lavender, lineWidth: Metrics.ringLineWidth)
                        Circle()
                            .trim(from: 0, to: isShown ? 1 : 0)
                            .stroke(Palette.violet, style: StrokeStyle(lineWidth: Metrics.ringLineWidth, lineCap: .round))
                            .rotationEffect(.degrees(-90))
                        VStack(spacing: 4) {
                            Text("You can spend")
                                .font(.rowDetail)
                                .foregroundStyle(.secondary)
                            Text(daily)
                                .font(.heroAmount)
                                .lineLimit(1)
                                .minimumScaleFactor(0.35)
                            Text("a day")
                                .font(.rowDetail)
                                .foregroundStyle(.secondary)
                        }
                        .padding(.horizontal, 40)
                        .scaleEffect(isShown || reduceMotion ? 1 : 0.9)
                        .opacity(isShown ? 1 : 0)
                    }
                    .frame(maxWidth: Metrics.ringMaxSize)
                    .aspectRatio(1, contentMode: .fit)
                    .padding(.horizontal, 44)

                    VStack(spacing: 6) {
                        if !model.plannedBills.isEmpty {
                            Text("Bills \(model.billsTotal.formatted(locale: locale)) are already counted")
                        }
                        Text("Payday in ^[\(model.daysToPayday) day](inflect: true)")
                    }
                    .font(.rowDetail)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                }
            }
            .frame(maxWidth: .infinity)
            .padding(.horizontal)
        }
        .scrollBounceBehavior(.basedOnSize)
        .sensoryFeedback(.success, trigger: isShown)
        .task {
            withAnimation(.spring(duration: 1.0, bounce: 0.2)) {
                isShown = true
            }
        }
    }

    private var daily: String {
        Money(minorUnits: model.allowance.dailyAmount, currencyCode: model.currencyCode).formatted(locale: locale, showsFraction: false)
    }
}
