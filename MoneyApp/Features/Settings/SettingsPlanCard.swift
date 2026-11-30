import SwiftUI

/// The top of Settings, as on the board: your plan in one line, then three facts
/// on small tiles (left today, currency, Free or Pro). Read-only: each fact is
/// changed further down the page.
struct SettingsPlanCard: View {
    @Environment(MoneyStore.self) private var store
    @Environment(PurchaseManager.self) private var purchases
    @Environment(\.locale) private var locale

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 14) {
                Image.app("person")
                    .font(.title3)
                    .foregroundStyle(Palette.violetText)
                    .frame(width: 56, height: 56)
                    .background(Palette.lavender, in: .circle)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Your plan")
                        .font(.caption)
                        .textCase(.uppercase)
                        .foregroundStyle(Palette.iron)
                    Text("\(store.plan.limit.formatted(locale: locale, showsFraction: false)) until \(store.plan.end.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated)))")
                        .font(.medeo(24, weight: .semibold, relativeTo: .title2))
                        .lineLimit(2)
                        .minimumScaleFactor(0.8)
                }
            }
            .accessibilityElement(children: .combine)

            HStack(spacing: 8) {
                fact("Left today", value: Money(minorUnits: store.allowance.remainingToday, currencyCode: store.currencyCode).formatted(locale: locale))
                fact("Currency", value: store.currencyCode)
                fact("Money", value: purchases.isPro ? "Pro" : String(localized: "Free"))
            }
        }
        .padding(18)
        .background(Palette.paper, in: .rect(cornerRadius: Metrics.cardRadius))
    }

    private func fact(_ title: LocalizedStringResource, value: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
                .font(.caption)
                .foregroundStyle(Palette.iron)
            Text(value)
                .font(.rowValue)
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.7)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .background(Palette.bone, in: .rect(cornerRadius: Metrics.tileRadius))
        .accessibilityElement(children: .combine)
    }
}
