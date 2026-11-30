import SwiftUI

/// Today's number as on the design board: "You can spend today", the amount
/// big, a bar of how much of today's money is left, and the caption under it.
/// The amount rolls digit by digit (`numericText`) and shrinks to fit any width.
///
/// Once per app open, the amount rolls from the figure you last saw to today's,
/// so a new day or a payment caught while you were away is visible as a change.
/// If nothing changed it rolls up from zero. Not on tab switches or closing a
/// sheet, and not with Reduce Motion.
struct TodayAmountView: View {
    let allowance: DailyAllowance
    let currencyCode: String
    @Environment(\.locale) private var locale
    @Environment(AppRouter.self) private var router
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// The figure shown at the start of an open's roll; nil shows the real amount.
    @State private var openingAmount: Int?

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(allowance.isOver ? "You're over today" : "You can spend today")
                .font(.rowTitle)
                .foregroundStyle(Palette.ink)
                .id(allowance.isOver)
                .transition(.blurReplace)

            Text(amountText)
                .font(.heroAmount)
                .foregroundStyle(allowance.isOver ? Palette.over : Palette.ink)
                .lineLimit(1)
                .minimumScaleFactor(0.4)
                .rollingNumber(shownAmount)

            ProgressView(value: allowance.ringProgress)
                .progressViewStyle(TodayBarStyle(tint: allowance.isOver ? Palette.over : Palette.violet))
                .animation(.appSmooth, value: allowance.ringProgress)
                .padding(.top, 6)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .animation(.appSmooth, value: allowance.isOver)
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

}

/// A 10 pt bar: lavender track, violet fill for what's left today.
private struct TodayBarStyle: ProgressViewStyle {
    let tint: Color

    func makeBody(configuration: Configuration) -> some View {
        Capsule()
            .fill(Palette.lavender)
            .frame(height: 10)
            .overlay(alignment: .leading) {
                GeometryReader { proxy in
                    Capsule()
                        .fill(tint)
                        .frame(width: proxy.size.width * (configuration.fractionCompleted ?? 0))
                }
            }
            .clipShape(.capsule)
    }
}

#Preview {
    TodayAmountView(allowance: DailyAllowance(dailyAmount: 5_385, spentToday: 1_200, daysLeft: 13, tomorrowAmount: nil), currencyCode: "GBP")
        .environment(AppRouter())
}
