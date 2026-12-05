import SwiftUI

/// Today's number as on the design board: "You can spend today", the amount
/// big, a bar of how much of today's money is left, and the caption under it.
/// The amount rolls digit by digit (`numericText`) and shrinks to fit any width.
///
/// Once per app open, the amount rolls from the figure you last saw to today's,
/// so a new day or a payment caught while you were away is visible as a change.
/// If nothing changed it renders immediately. Not on tab switches or closing a
/// sheet, and not with Reduce Motion.
struct TodayAmountView: View {
    let allowance: DailyAllowance
    let currencyCode: String
    var isMasked = false
    @Environment(\.locale) private var locale
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(AppRouter.self) private var router
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// The figure shown at the start of an open's roll; nil shows the real amount.
    @State private var openingAmount: Int?
    @State private var rollTask: Task<Void, Never>?

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(allowance.isOver ? "You're over today" : "You can spend today")
                .font(.rowTitle)
                .foregroundStyle(Palette.ink)
                .id(allowance.isOver)
                .transition(reduceMotion ? .opacity : AnyTransition(.blurReplace))

            amountText
                .font(.heroAmount)
                .tracking(-1.0)
                .foregroundStyle(allowance.isOver ? Palette.over : Palette.ink)
                .lineLimit(1)
                .minimumScaleFactor(0.4)
                .contentTransition(isMasked || reduceMotion ? .opacity : .numericText(value: Double(shownAmount)))
                .animation(reduceMotion ? nil : .appSmooth, value: isMasked)

            TodayBar(progress: allowance.ringProgress, tint: allowance.isOver ? Palette.over : Palette.violet)
                .animation(reduceMotion ? nil : .appSmooth, value: allowance.ringProgress)
                .padding(.top, 6)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .animation(reduceMotion ? nil : .appSmooth, value: allowance.isOver)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(isMasked ? Text("Hidden") : (allowance.isOver ? Text("Over today by \(realAmountText)") : Text("You can spend \(realAmountText) today")))
        .onAppear(perform: rollForOpen)
        .onDisappear { rollTask?.cancel(); openingAmount = nil }
        .onChange(of: reduceMotion) { _, reduced in
            if reduced { rollTask?.cancel(); openingAmount = nil }
        }
        .onChange(of: isMasked) { _, masked in
            if masked { rollTask?.cancel(); openingAmount = nil }
        }
        .onChange(of: router.opens) { rollForOpen() }
        .onChange(of: allowance.remainingToday) { _, amount in remember(amount) }
    }

    private var shownAmount: Int { openingAmount ?? allowance.remainingToday }

    private var amountText: Text {
        if isMasked { return Text("••••••") }
        let color = allowance.isOver ? Palette.over : Palette.ink
        return BalanceTypography.text(Money(minorUnits: abs(shownAmount), currencyCode: currencyCode),
                                      locale: locale, primary: color,
                                      secondary: allowance.isOver ? color : Palette.iron,
                                      increasedContrast: contrast == .increased)
    }

    /// VoiceOver always hears today's figure, never the starting point of the roll.
    private var realAmountText: String {
        Money(minorUnits: abs(allowance.remainingToday), currencyCode: currencyCode).formatted(locale: locale)
    }

    private var lastSeenKey: String { Self.lastSeenKey(currencyCode) }

    private static func lastSeenKey(_ currencyCode: String) -> String {
        "today.lastSeenAmount.\(currencyCode)"
    }

    private func remember(_ amount: Int) {
        UserDefaults.standard.set(amount, forKey: lastSeenKey)
    }

    /// Onboarding ends on this exact number, so Today's first open doesn't roll it up
    /// from zero as if it were new: the figure arrives already known.
    static func markSeen(_ amount: Int, currencyCode: String) {
        UserDefaults.standard.set(amount, forKey: lastSeenKey(currencyCode))
        UserDefaults.standard.set(true, forKey: arrivesKnownKey)
    }

    private static let arrivesKnownKey = "today.arrivesKnown"

    private func rollForOpen() {
        guard router.rolledForOpen != router.opens else { return }
        router.rolledForOpen = router.opens
        let current = allowance.remainingToday
        let lastSeen = UserDefaults.standard.object(forKey: lastSeenKey) as? Int
        remember(current)
        // Straight from onboarding's reveal: the number is already known, don't roll it.
        if UserDefaults.standard.bool(forKey: Self.arrivesKnownKey) {
            UserDefaults.standard.removeObject(forKey: Self.arrivesKnownKey)
            return
        }
        guard !reduceMotion, !isMasked else { return }

        let start = lastSeen ?? 0
        guard start != current else { return }
        // Jump to the starting figure without animating, then roll to today's.
        var jump = Transaction()
        jump.disablesAnimations = true
        withTransaction(jump) { openingAmount = start }
        rollTask?.cancel()
        rollTask = Task {
            do { try await Task.sleep(for: .milliseconds(300)) } catch { return }
            guard !Task.isCancelled else { return }
            openingAmount = nil
        }
    }

}

#Preview {
    TodayAmountView(allowance: DailyAllowance(dailyAmount: 5_385, spentToday: 1_200, daysLeft: 13, tomorrowAmount: nil), currencyCode: "GBP")
        .environment(AppRouter())
}
