import SwiftUI

/// The peak of onboarding: the sum builds line by line (money, minus bills, over
/// days) and lands on the daily number. Real numbers, so no fake "building" wait.
struct RevealStep: View {
    let model: OnboardingModel
    @State private var shown = 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.locale) private var locale

    private let lastStage = 4

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                if model.billsExceedMoney {
                    overBudget
                } else {
                    line(1, label: "On your card", value: model.formatted(model.balance.minorUnits, locale: locale), color: Palette.ink)
                    line(2, label: "Bills before payday", value: "−" + model.formatted(model.billsTotal, locale: locale), color: Palette.careText)
                    line(3, label: "Days until payday", value: "÷ \(model.daysToPayday)", color: Palette.ink)
                    Divider()
                        .opacity(shown >= 3 ? 1 : 0)
                    numberCard
                        .padding(.top, 12)
                        .opacity(shown >= lastStage ? 1 : 0)
                        .scaleEffect(shown >= lastStage || reduceMotion ? 1 : 0.92)
                    Text("Spend under it and payday comes with money left. Spend less today, and tomorrow's number goes up.")
                        .font(.rowTitle)
                        .lineHeight(.multiple(factor: Metrics.readingLineHeight))
                        .foregroundStyle(Palette.iron)
                        .fixedSize(horizontal: false, vertical: true)
                        .opacity(shown >= lastStage ? 1 : 0)
                }
            }
            .padding(.horizontal, 24)
            .padding(.top, 24)
            .padding(.bottom, 24)
        }
        .scrollBounceBehavior(.basedOnSize)
        .haptic(.impact(weight: .light), trigger: shown)
        .haptic(.success, trigger: shown >= lastStage)
        .task { await reveal() }
    }

    private func line(_ stage: Int, label: LocalizedStringKey, value: String, color: Color) -> some View {
        HStack(alignment: .firstTextBaseline) {
            Text(label)
                .font(.medeo(20, relativeTo: .title3))
                .foregroundStyle(Palette.iron)
            Spacer(minLength: 8)
            Text(value)
                .font(.sectionTitle)
                .foregroundStyle(color)
        }
        .opacity(shown >= stage ? 1 : 0)
        .offset(y: shown >= stage || reduceMotion ? 0 : 12)
        .accessibilityElement(children: .combine)
    }

    private var numberCard: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("You can spend")
                .font(.rowTitle)
            Text(model.formatted(shown >= lastStage ? model.allowance.dailyAmount : 0, locale: locale))
                .font(.heroAmount)
                .lineLimit(1)
                .minimumScaleFactor(0.5)
                .rollingNumber(shown >= lastStage ? model.allowance.dailyAmount : 0)
            Text("every day until payday")
                .font(.rowTitle)
        }
        .foregroundStyle(Palette.inkInverse)
        .padding(24)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Palette.violetText, in: .rect(cornerRadius: Metrics.cardRadius))
        .accessibilityElement(children: .combine)
    }

    private var overBudget: some View {
        ContentUnavailableView {
            Label("Your bills are more than your money.", systemImage: "exclamationmark.triangle")
        } description: {
            Text("Check the balance or the bills you added.")
        } actions: {
            Button("Change bills", action: model.goToBills)
                .buttonStyle(.glassProminent)
        }
    }

    private func reveal() async {
        guard shown == 0 else { return }
        if reduceMotion {
            shown = lastStage
            return
        }
        for stage in 1...lastStage {
            try? await Task.sleep(for: .milliseconds(stage == lastStage ? 650 : 500))
            guard !Task.isCancelled else { return }
            withAnimation(stage == lastStage ? .appCelebrate : .appCard) { shown = stage }
        }
    }
}
