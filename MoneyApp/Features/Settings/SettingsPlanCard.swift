import SwiftUI

/// The top of Settings, as on the board: your plan in one line, then three facts
/// on small tiles (left today, currency, Free or Pro). Read-only: each fact is
/// changed further down the page.
struct SettingsPlanCard: View {
    @Environment(MoneyStore.self) private var store
    @Environment(PurchaseManager.self) private var purchases
    @AppStorage("today.maskBalances") private var maskBalances = false
    @Environment(\.locale) private var locale
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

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
                    Text("\(maskBalances ? "••••••" : store.plan.limit.formatted(locale: locale)) until \(store.plan.end.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated).locale(locale)))")
                        .font(.medeo(24, weight: .semibold, relativeTo: .title2))
                        .lineLimit(2)
                        .minimumScaleFactor(0.8)
                }
            }
            .accessibilityElement(children: .combine)

            if dynamicTypeSize.isAccessibilitySize {
                VStack(spacing: 8) { facts }
            } else {
                ViewThatFits(in: .horizontal) {
                    Grid(horizontalSpacing: 8, verticalSpacing: 8) {
                        GridRow { facts }
                    }
                    VStack(spacing: 8) { facts }
                }
            }
        }
        .padding(.horizontal, Metrics.groupedHorizontal)
        .padding(.vertical, Metrics.groupedVertical)
        .background(Palette.paper, in: .rect(cornerRadius: Metrics.cardRadius))
    }

    @ViewBuilder
    private var facts: some View {
        fact("Left today", value: maskBalances ? "••••••" : Money(minorUnits: store.allowance.remainingToday, currencyCode: store.currencyCode).formatted(locale: locale))
        fact("Currency", value: store.currencyCode)
        fact("settings.membership.plan", value: purchases.isPro ? "Pro" : AppLanguage.localized("Free", locale: locale))
    }

    private func fact(_ title: LocalizedStringResource, value: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
                .font(.caption)
                .foregroundStyle(Palette.iron)
                .fixedSize(horizontal: !dynamicTypeSize.isAccessibilitySize, vertical: true)
            Text(value)
                .font(.rowValue)
                .monospacedDigit()
                .lineLimit(dynamicTypeSize.isAccessibilitySize ? nil : 1)
                .fixedSize(horizontal: !dynamicTypeSize.isAccessibilitySize, vertical: true)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .background(Palette.bone, in: .rect(cornerRadius: Metrics.tileRadius))
        .accessibilityElement(children: .combine)
    }
}
