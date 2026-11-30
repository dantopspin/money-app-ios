import SwiftUI

/// The big ring: how much of today's money is left, with the amount inside.
/// The amount rolls digit by digit (`numericText`) and shrinks to fit any width.
///
/// Once per app open, the amount rolls from the figure you last saw to today's,
/// so a new day or a payment caught while you were away is visible as a change.
/// If nothing changed it rolls up from zero. Not on tab switches or closing a
/// sheet, and not with Reduce Motion.
struct SpendRingView: View {
    let allowance: DailyAllowance
    let currencyCode: String
    @Environment(\.locale) private var locale
    @Environment(AppRouter.self) private var router
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// The figure shown at the start of an open's roll; nil shows the real amount.
    @State private var openingAmount: Int?

    var body: some View {
        ZStack {
            Circle()
                .stroke(Palette.lavender, lineWidth: Metrics.ringLineWidth)

            Circle()
                .trim(from: 0, to: allowance.ringProgress)
                .stroke(ringColor, style: StrokeStyle(lineWidth: Metrics.ringLineWidth, lineCap: .round))
                .rotationEffect(.degrees(-90))
                .animation(.appSmooth, value: allowance.ringProgress)

            VStack(spacing: 4) {
                Text(allowance.isOver ? "You're over today" : "You can spend today")
                    .font(.rowDetail)
                    .foregroundStyle(Palette.iron)
                    // Two states blend into one morph instead of a hard swap.
                    .id(allowance.isOver)
                    .transition(.blurReplace)

                Text(amountText)
                    .font(.heroAmount)
                    .foregroundStyle(allowance.isOver ? Palette.over : Palette.ink)
                    .lineLimit(1)
                    .minimumScaleFactor(0.35)
                    .rollingNumber(shownAmount)
            }
            .padding(.horizontal, Metrics.ringLineWidth + 20)
            .animation(.appSmooth, value: allowance.isOver)
        }
        .frame(maxWidth: Metrics.ringMaxSize)
        .aspectRatio(1, contentMode: .fit)
        .padding(.horizontal, 44)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(allowance.isOver ? Text("Over today by \(realAmountText)") : Text("You can spend \(realAmountText) today"))
        .onAppear(perform: rollForOpen)
        .onChange(of: router.opens) { rollForOpen() }
        .onChange(of: allowance.remainingToday) { _, amount in remember(amount) }
    }

    private var shownAmount: Int { openingAmount ?? allowance.remainingToday }

    private var amountText: String {
        Money(minorUnits: abs(shownAmount), currencyCode: currencyCode).formatted(locale: locale)
    }

    /// VoiceOver always hears today's figure, never the starting point of the roll.
    private var realAmountText: String {
        Money(minorUnits: abs(allowance.remainingToday), currencyCode: currencyCode).formatted(locale: locale)
    }

    private var lastSeenKey: String { "today.lastSeenAmount.\(currencyCode)" }

    private func remember(_ amount: Int) {
        UserDefaults.standard.set(amount, forKey: lastSeenKey)
    }

    private func rollForOpen() {
        guard router.rolledForOpen != router.opens else { return }
        router.rolledForOpen = router.opens
        let current = allowance.remainingToday
        let lastSeen = UserDefaults.standard.object(forKey: lastSeenKey) as? Int
        remember(current)
        guard !reduceMotion else { return }

        let start = lastSeen.flatMap { $0 == current ? nil : $0 } ?? 0
        guard start != current else { return }
        // Jump to the starting figure without animating, then roll to today's.
        var jump = Transaction()
        jump.disablesAnimations = true
        withTransaction(jump) { openingAmount = start }
        Task {
            do { try await Task.sleep(for: .milliseconds(300)) } catch { return }
            openingAmount = nil
        }
    }

    private var ringColor: Color {
        allowance.isOver ? Palette.over : Palette.violet
    }
}

#Preview {
    SpendRingView(allowance: DailyAllowance(dailyAmount: 5_385, spentToday: 1_200, daysLeft: 13, tomorrowAmount: nil), currencyCode: "GBP")
        .environment(AppRouter())
}
