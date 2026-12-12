import SwiftUI

/// Today's front card in the stack: what you can spend today, on a deep violet card
/// with the same finish as the cards behind it (gradient, sheen, highlight, elevation).
///
/// "Today" and the days to payday, the amount (it rolls once per open, as before),
/// what it means, a bar of today's money left, then spent and the daily amount.
/// White words on `Palette.todayCard`, which stays deep in Dark Mode; the violet
/// glow under it is far fainter there (`Metrics.todayCardGlowDark`).
struct TodayCard: View {
    let allowance: DailyAllowance
    let currencyCode: String
    let daysUntilPayday: Int
    var isMasked = false
    var flexiblePlan = false
    @Environment(\.locale) private var locale
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            header

            TodayAmountView(allowance: allowance, currencyCode: currencyCode, isMasked: isMasked, onCard: true)
                .padding(.top, 14)
                .accessibilityHidden(true)

            Text(caption)
                .font(.rowDetail)
                .foregroundStyle(secondary)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 4)
                .id(allowance.isOver)
                .transition(reduceMotion ? .opacity : AnyTransition(.blurReplace))

            if allowance.isEstimate {
                Text("Estimate · Funds held until foreign-currency rates are available.")
                    .font(.caption)
                    .foregroundStyle(secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, 4)
            }

            Spacer(minLength: 18)

            bar
            footer
                .padding(.top, 8)
        }
        .foregroundStyle(Palette.onTodayCard)
        .padding(.horizontal, Metrics.cardContentInset)
        .padding(.vertical, 20)
        .frame(maxWidth: .infinity, minHeight: 220, alignment: .topLeading)
        .background { TodayCardSurface() }
        .animation(reduceMotion ? nil : .appSmooth, value: allowance.isOver)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(spokenSummary))
    }

    // MARK: Parts

    private var header: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 8) {
                title
                Spacer(minLength: 8)
                daysPill
            }
            VStack(alignment: .leading, spacing: 8) {
                title
                daysPill
            }
        }
    }

    private var title: some View {
        Text(allowance.isOver ? "You're over today" : "Today")
            .font(.rowValue)
            .lineLimit(2)
    }

    private var daysPill: some View {
        Text(daysText)
            .font(.caption)
            .lineLimit(1)
            .minimumScaleFactor(0.75)
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .background(Palette.onTodayCard.opacity(0.16), in: .capsule)
    }

    private var bar: some View {
        Capsule()
            .fill(Palette.onTodayCard.opacity(0.22))
            .frame(height: 6)
            .overlay(alignment: .leading) {
                GeometryReader { proxy in
                    Capsule()
                        .fill(Palette.onTodayCard)
                        .frame(width: proxy.size.width * allowance.ringProgress)
                }
            }
            .clipShape(.capsule)
            .animation(reduceMotion ? nil : .appSmooth, value: allowance.ringProgress)
            .accessibilityHidden(true)
    }

    private var footer: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 8) {
                spentText
                Spacer(minLength: 8)
                dailyText
            }
            VStack(alignment: .leading, spacing: 2) {
                spentText
                dailyText
            }
        }
        .font(.rowDetail)
        .foregroundStyle(secondary)
    }

    private var spentText: some View {
        Text(isMasked ? AppLanguage.localized("•••••• spent", locale: locale) : AppLanguage.localized("\(format(allowance.spentToday)) spent", locale: locale))
            .lineLimit(1)
            .minimumScaleFactor(0.75)
    }

    private var dailyText: some View {
        Text(isMasked ? AppLanguage.localized("•••••• a day", locale: locale) : AppLanguage.localized("\(format(allowance.dailyAmount)) a day", locale: locale))
            .lineLimit(1)
            .minimumScaleFactor(0.75)
    }

    // MARK: Words

    /// Increase Contrast: every word in full white.
    private var secondary: Color {
        contrast == .increased ? Palette.onTodayCard : Palette.onTodayCardSecondary
    }

    private var daysText: String {
        if flexiblePlan { return AppLanguage.localized("Days left: \(daysUntilPayday)", locale: locale) }
        return switch daysUntilPayday {
        case ...0: AppLanguage.localized("Payday today", locale: locale)
        case 1: AppLanguage.localized("Payday tomorrow", locale: locale)
        default: AppLanguage.localized("\(daysUntilPayday) days to payday", locale: locale)
        }
    }

    private var caption: String {
        guard allowance.isOver else { return AppLanguage.localized("left to spend today", locale: locale) }
        guard let tomorrow = allowance.tomorrowAmount else { return AppLanguage.localized("This is the last day of your plan. Nothing left to spend today.", locale: locale) }
        if isMasked { return AppLanguage.localized("Tomorrow you can spend ••••••.", locale: locale) }
        return AppLanguage.localized("Tomorrow you can spend \(format(tomorrow)).", locale: locale)
    }

    private var spokenSummary: String {
        if isMasked {
            var parts = [AppLanguage.localized("Today, hidden", locale: locale), daysText]
            if allowance.isEstimate {
                parts.append(AppLanguage.localized("Estimate. Funds held until foreign-currency rates are available.", locale: locale))
            }
            return parts.joined(separator: ". ")
        }
        let left = format(abs(allowance.remainingToday))
        let opening = allowance.isOver
            ? AppLanguage.localized("Over today by \(left)", locale: locale)
            : AppLanguage.localized("You can spend \(left) today", locale: locale)
        let details = AppLanguage.localized("\(format(allowance.spentToday)) spent, \(format(allowance.dailyAmount)) a day", locale: locale)
        var parts = [opening, details, daysText]
        if allowance.isOver {
            parts.append(caption)
        }
        if allowance.isEstimate {
            parts.append(AppLanguage.localized("Estimate. Funds held until foreign-currency rates are available.", locale: locale))
        }
        return parts.joined(separator: ". ")
    }

    private func format(_ minorUnits: Int) -> String {
        Money(minorUnits: minorUnits, currencyCode: currencyCode).formatted(locale: locale)
    }
}

#Preview {
    VStack(spacing: 24) {
        TodayCard(allowance: DailyAllowance(dailyAmount: 63_737, spentToday: 450, daysLeft: 27, tomorrowAmount: nil), currencyCode: "USD", daysUntilPayday: 27)
        TodayCard(allowance: DailyAllowance(dailyAmount: 5_385, spentToday: 7_225, daysLeft: 13, tomorrowAmount: 4_985), currencyCode: "GBP", daysUntilPayday: 13)
    }
    .padding()
    .environment(AppRouter())
}

/// The Today card's finish, shared by Today and onboarding's Welcome promise card:
/// the card tints' gradient, sheen and highlight, built on `Palette.todayCard`,
/// with the shared elevation and the violet glow (fainter in Dark Mode).
struct TodayCardSurface: View {
    @Environment(\.colorScheme) private var scheme
    @Environment(\.colorSchemeContrast) private var contrast

    /// The tint's finish, built on `todayCard` instead of a card tint: a gradient
    /// toned toward obsidian (darker only, so white words keep their contrast), the
    /// sheen's two shoulders, the white highlight and the shared elevation.
    var body: some View {
        let shape = RoundedRectangle(cornerRadius: Metrics.cardRadius, style: .continuous)
        let increased = contrast == .increased
        let toned = Palette.todayCard.mix(with: Palette.obsidian, by: increased ? 0 : 0.085, in: .device)
        let shoulder = increased ? Color.clear : Palette.todayCard.mix(with: Palette.obsidian, by: scheme == .dark ? 0.07 : 0.055, in: .device)
        return shape
            .fill(LinearGradient(colors: [Palette.todayCard, toned], startPoint: .topLeading, endPoint: .bottomTrailing))
            .overlay {
                // The sheen's two shoulders, sliding with the phone's tilt.
                MovingSheen(shoulder: shoulder)
            }
            .overlay {
                shape.strokeBorder(CardSurfaceStyle.highlight, lineWidth: 1)
                    .opacity(increased ? 0 : 1)
            }
            .modifier(CardElevation())
            .modifier(TiltShadow())
            .shadow(color: Palette.todayCard.opacity(scheme == .dark ? Metrics.todayCardGlowDark : Metrics.todayCardGlowLight), radius: 22, y: 12)
    }
}
