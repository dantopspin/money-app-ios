import SwiftUI

/// Permission priming: a lock screen with the person's real reminders drops in on a
/// loop (after Kavsoft's NotificationPermission sample), before iOS asks.
struct RemindersStep: View {
    @Environment(MoneyStore.self) private var store
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.locale) private var locale
    @State private var shown = 0

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                StepHeader(
                    title: "One nudge a day",
                    subtitle: "Your number each morning, and a heads-up the day before a bill. Nothing else."
                )
                lockScreen
                Text("You can change or turn off reminders anytime in Settings.")
                    .font(.rowDetail)
                    .foregroundStyle(Palette.iron)
                    .frame(maxWidth: .infinity, alignment: .center)
                    .multilineTextAlignment(.center)
            }
            .padding(.horizontal)
            .padding(.top, 8)
            .padding(.bottom, 24)
        }
        .scrollBounceBehavior(.basedOnSize)
        .softTopEdge()
        .haptic(.impact(flexibility: .soft, intensity: 0.5), trigger: shown)
        .task(id: reduceMotion) { await play() }
    }

    private var lockScreen: some View {
        VStack(spacing: 10) {
            Text("8:00")
                .font(.medeo(56, weight: .semibold, relativeTo: .largeTitle))
                .foregroundStyle(Palette.ink)
                .padding(.vertical, 8)
            if shown >= 1 {
                ReminderBubble(
                    title: "Good morning",
                    time: "now",
                    detail: "You can spend \(amount(store.allowance.dailyAmount)) today."
                )
                .transition(reduceMotion ? .opacity : .appRise)
            }
            if shown >= 2 {
                if let bill = store.bills.first {
                    ReminderBubble(
                        title: "\(bill.name) is due tomorrow",
                        time: "yesterday",
                        detail: "\(amount(bill.amount.minorUnits)) is already counted in your daily number."
                    )
                    .transition(reduceMotion ? .opacity : .appRise)
                } else {
                    ReminderBubble(
                        title: "Rent is due tomorrow",
                        time: "yesterday",
                        detail: "Bills you add are counted before they're due."
                    )
                    .transition(reduceMotion ? .opacity : .appRise)
                }
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, minHeight: 320, alignment: .top)
        .background(
            LinearGradient(colors: [Palette.violetText, Palette.obsidian], startPoint: .topLeading, endPoint: .bottomTrailing),
            in: .rect(cornerRadius: Metrics.cardRadius)
        )
        .environment(\.colorScheme, .dark)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(Text("Example reminders"))
    }

    private func amount(_ minorUnits: Int) -> String {
        Money(minorUnits: minorUnits, currencyCode: store.currencyCode).formatted(locale: locale, showsFraction: false)
    }

    private func play() async {
        if reduceMotion {
            shown = 2
            return
        }
        while !Task.isCancelled {
            for stage in 1...2 {
                try? await Task.sleep(for: .milliseconds(stage == 1 ? 500 : 800))
                guard !Task.isCancelled, !reduceMotion else {
                    if reduceMotion { shown = 2 }
                    return
                }
                withAnimation(.appCard) { shown = stage }
            }
            try? await Task.sleep(for: .seconds(3))
            guard !Task.isCancelled, !reduceMotion else {
                if reduceMotion { shown = 2 }
                return
            }
            withAnimation(.appSmooth) { shown = 0 }
        }
    }
}

private struct ReminderBubble: View {
    let title: LocalizedStringKey
    let time: LocalizedStringKey
    let detail: LocalizedStringKey

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Image.app("circle.dashed")
                .font(.rowTitle)
                .foregroundStyle(Palette.inkInverse)
                .frame(width: 38, height: 38)
                .background(Palette.violetText, in: .rect(cornerRadius: Metrics.chipRadius))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                HStack {
                    Text(title)
                        .font(.rowTitle)
                    Spacer(minLength: 8)
                    Text(time)
                        .font(.caption)
                        .foregroundStyle(Palette.iron)
                }
                Text(detail)
                    .font(.rowDetail)
                    .lineHeight(.multiple(factor: Metrics.readingLineHeight))
                    .foregroundStyle(Palette.iron)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(12)
        .background(.regularMaterial, in: .rect(cornerRadius: Metrics.cardRadius))
    }
}
