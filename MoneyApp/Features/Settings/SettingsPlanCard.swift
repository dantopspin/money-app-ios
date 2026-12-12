import SwiftUI

/// Compact membership overview with three contextual shortcuts.
struct SettingsPlanCard: View {
    @Environment(MoneyStore.self) private var store
    @Environment(PurchaseManager.self) private var purchases
    @AppStorage("today.maskBalances") private var maskBalances = false
    @Environment(\.locale) private var locale
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var onToday: () -> Void = {}
    var onCurrency: () -> Void = {}
    var onMembership: () -> Void = {}

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            let headerLayout = dynamicTypeSize.isAccessibilitySize
                ? AnyLayout(VStackLayout(alignment: .leading, spacing: 14))
                : AnyLayout(HStackLayout(spacing: 14))
            headerLayout {
                Image.app("person")
                    .font(.title3)
                    .foregroundStyle(Palette.violetText)
                    .frame(width: 56, height: 56)
                    .background(Palette.lavender, in: .circle)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text(verbatim: "Koppi")
                        .font(.medeo(24, weight: .semibold, relativeTo: .title2))
                        .lineLimit(2)
                        .minimumScaleFactor(0.8)
                    Text(membershipStatus)
                        .font(.caption)
                        .foregroundStyle(Palette.iron)
                }
                if !dynamicTypeSize.isAccessibilitySize { Spacer(minLength: 0) }
                if !purchases.isPro {
                    Button(action: onMembership) {
                        Text("Explore Pro")
                            .font(.medeo(15, weight: .semibold, relativeTo: .subheadline))
                            .foregroundStyle(Palette.violetText)
                            .padding(.horizontal, 14)
                            .frame(minHeight: 34)
                            .background(Palette.lavender, in: .capsule)
                            .frame(minHeight: Metrics.minTapTarget)
                            .contentShape(.rect)
                    }
                    .buttonStyle(.pressableAction)
                    .accessibilityIdentifier("settings.explorePro")
                }
            }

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
        fact("Left today", value: maskBalances ? "••••••" : Money(minorUnits: store.allowance.remainingToday, currencyCode: store.currencyCode).formatted(locale: locale), hint: "Return to Today", identifier: "settings.shortcut.today", action: onToday)
        fact("Currency", value: store.currencyCode, hint: "Open currency settings", identifier: "settings.shortcut.currency", action: onCurrency)
        fact("settings.membership.plan", value: membershipStatus, hint: "Open membership settings", identifier: "settings.shortcut.membership", action: onMembership)
    }

    private var membershipStatus: String {
        if purchases.isLifetime { return AppLanguage.localized("Lifetime", locale: locale) }
        return purchases.isPro ? "Pro" : AppLanguage.localized("Free", locale: locale)
    }

    private func fact(_ title: LocalizedStringResource, value: String, hint: LocalizedStringResource, identifier: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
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
                    .accessibilityLabel(value == "••••••" ? Text("Hidden") : Text(value))
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
            .background(Palette.bone, in: .rect(cornerRadius: Metrics.tileRadius))
            .contentShape(.rect)
            .frame(minHeight: Metrics.minTapTarget)
        }
        .buttonStyle(.pressableAction)
        .accessibilityElement(children: .combine)
        .accessibilityHint(Text(hint))
        .accessibilityIdentifier(identifier)
    }
}
