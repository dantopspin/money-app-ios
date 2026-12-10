import SwiftUI

/// Payday came round and the app opened the next cycle by itself. This says how
/// the last one went, once, and then gets out of the way.
///
/// It is the only moment the product has to look back, so it leads with the one
/// number that matters — what was left — and nothing else.
struct CycleSummaryCard: View {
    let summary: CycleSummary
    var isMasked = false
    let onDismiss: () -> Void

    @Environment(\.locale) private var locale
    @Environment(\.calendar) private var calendar

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .firstTextBaseline) {
                Text("Last \(summary.days(calendar: calendar)) days")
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

            VStack(alignment: .leading, spacing: 4) {
                stableText(headline, masked: summary.isOver ? AppLanguage.localized("•••••• over", locale: locale) : AppLanguage.localized("•••••• left over", locale: locale))
                    .font(.medeo(32, weight: .semibold, relativeTo: .title))
                    .foregroundStyle(summary.isOver ? Palette.over : Palette.ink)
                    .contentTransition(.opacity)
                stableText(detail, masked: maskedDetail)
                    .font(.rowDetail)
                    .foregroundStyle(Palette.iron)
            }

            Text("A new payday means a new number. Bills have moved on to their next dates.")
                .font(.rowDetail)
                .foregroundStyle(Palette.iron)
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

    private var maskedDetail: String {
        guard summary.billsDue > 0 else { return AppLanguage.localized("•••••• spent.", locale: locale) }
        return AppLanguage.localized("•••••• spent · \(summary.billsPaid) of \(summary.billsDue) bills paid.", locale: locale)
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
