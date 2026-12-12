import SwiftUI

/// Payday came round and the app opened the next cycle by itself. This says how
/// the last one went, once, and then gets out of the way.
struct CycleSummaryCard: View {
    let summary: CycleSummary
    var isMasked = false
    var previous: CycleSummary? = nil
    var reviewPlan: (() -> Void)? = nil
    let onDismiss: () -> Void

    @Environment(\.locale) private var locale
    @Environment(\.calendar) private var calendar

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .firstTextBaseline) {
                Text("Previous period")
                    .font(.rowTitle)
                Spacer(minLength: 8)
                Button {
                    onDismiss()
                } label: {
                    Image.app("xmark")
                        .font(.medeo(13, weight: .semibold, relativeTo: .footnote))
                        .foregroundStyle(Palette.iron)
                        .frame(width: 28, height: 28)
                        .background(Palette.bone, in: .circle)
                        .frame(width: Metrics.minTapTarget, height: Metrics.minTapTarget)
                        .contentShape(.rect)
                }
                .buttonStyle(.pressableAction)
                .accessibilityLabel(Text("Hide"))
            }

            if summary.hasUnpricedPayments == true {
                Text("Some exchange rates were missing when this period ended. Check History for updated amounts.")
                    .font(.rowDetail)
            } else {
                VStack(alignment: .leading, spacing: 4) {
                    stableText(headline, masked: "••••••")
                        .font(.medeo(32, weight: .semibold, relativeTo: .title))
                        .foregroundStyle(!isMasked && summary.isOver ? Palette.over : Palette.ink)
                    stableText(detail, masked: "••••••")
                        .font(.rowDetail)
                        .foregroundStyle(Palette.iron)
                    if let change = summary.spendingChange(from: previous, calendar: calendar) {
                        let amount = change.magnitude.formatted(locale: locale)
                        let line = change.isNegative
                            ? AppLanguage.localized("You spent \(amount) less than the previous period.", locale: locale)
                            : AppLanguage.localized("You spent \(amount) more than the previous period.", locale: locale)
                        stableText(line, masked: "••••••")
                            .font(.rowDetail)
                    }
                }
            }

            Text("Your new plan starts from your account balances. Set money aside again if needed.")
                .font(.rowDetail)
                .foregroundStyle(Palette.iron)
            if let reviewPlan, !isMasked {
                Button("Review bills and reserve", action: reviewPlan)
                    .frame(minHeight: Metrics.minTapTarget)
                    .tint(Palette.violetText)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding()
        .background(Palette.paper, in: .rect(cornerRadius: Metrics.cardRadius))
        .accessibilityElement(children: .contain)
    }

    private func stableText(_ visible: String, masked: String) -> some View {
        ZStack(alignment: .leading) {
            Text(visible).hidden().accessibilityHidden(true)
            Text(masked).hidden().accessibilityHidden(true)
            Text(isMasked ? masked : visible)
                .contentTransition(.opacity)
                .accessibilityLabel(Text(isMasked ? AppLanguage.localized("Hidden", locale: locale) : visible))
        }
        .animation(.appSmooth, value: isMasked)
    }

    private var headline: String {
        let left = summary.leftOver
        return left.isNegative
            ? AppLanguage.localized("\(left.magnitude.formatted(locale: locale)) over", locale: locale)
            : AppLanguage.localized("\(left.formatted(locale: locale)) left over", locale: locale)
    }

    private var detail: String {
        let spent = summary.spent.formatted(locale: locale)
        guard summary.billsDue > 0 else {
            return AppLanguage.localized("\(spent) spent.", locale: locale)
        }
        return AppLanguage.localized("\(spent) spent · \(summary.billsPaid) of \(summary.billsDue) bills paid.", locale: locale)
    }
}

#Preview {
    CycleSummaryCard(
        summary: CycleSummary(
            start: .now.addingTimeInterval(-30 * 86_400),
            end: .now,
            limit: Money(minorUnits: 200_000, currencyCode: "GBP"),
            spent: Money(minorUnits: 183_240, currencyCode: "GBP"),
            billsPaid: 3,
            billsDue: 3
        ),
        onDismiss: {}
    )
    .padding()
    .background(Palette.ground)
}
