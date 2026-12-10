import SwiftUI

/// "£53.85 a day until payday · £12.00 spent today", or the over-budget message.
struct AllowanceCaption: View {
    let allowance: DailyAllowance
    let currencyCode: String
    let daysUntilPayday: Int
    var isMasked = false
    @Environment(\.locale) private var locale
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            if allowance.isEstimate {
                Text("Estimate · Funds held until foreign-currency rates are available.")
                    .font(.rowDetail)
                    .foregroundStyle(Palette.careText)
            }
        ZStack {
            // Two states blend into one morph (blur crossfade) instead of a hard swap.
            if allowance.isOver, let tomorrow = allowance.tomorrowAmount {
                stableText(visible: AppLanguage.localized("Tomorrow you can spend \(format(tomorrow)).", locale: locale), masked: AppLanguage.localized("Tomorrow you can spend ••••••.", locale: locale))
                    .transition(reduceMotion ? .opacity : AnyTransition(.blurReplace))
            } else {
                stableText(visible: AppLanguage.localized("\(format(allowance.dailyAmount)) a day until payday · \(format(allowance.spentToday)) spent today", locale: locale), masked: AppLanguage.localized("•••••• a day until payday · •••••• spent today", locale: locale))
                    .transition(reduceMotion ? .opacity : AnyTransition(.blurReplace))
            }
        }
        }
        .animation(.appSmooth, value: allowance.isOver)
        .font(.rowDetail)
        .foregroundStyle(Palette.iron)
        .multilineTextAlignment(.leading)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    // Both variants reserve the same height; only the visible variant is accessible.
    private func stableText(visible: String, masked: String) -> some View {
        ZStack(alignment: .leading) {
            Text(visible).hidden().accessibilityHidden(true)
            Text(masked).hidden().accessibilityHidden(true)
            Text(isMasked ? masked : visible)
                .contentTransition(.opacity)
                .accessibilityLabel(Text(isMasked ? AppLanguage.localized("Hidden", locale: locale) : visible))
        }
        .animation(.appSmooth, value: isMasked)
    }

    private func format(_ minorUnits: Int) -> String {
        Money(minorUnits: minorUnits, currencyCode: currencyCode).formatted(locale: locale)
    }
}
