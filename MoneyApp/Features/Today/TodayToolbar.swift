import SwiftUI

/// Profile (Settings) on the leading side; Charts and the Check list (with its count)
/// on the trailing side. Add (Type, Say, Snap) is the + in the tab bar. System toolbar items get Liquid Glass and adapt to
/// iPhone Duo's vertical bar.
struct TodayToolbar: ToolbarContent {
    /// Settings, Charts and the Check list each grow out of their button (`ZoomSource`).
    let zoom: Namespace.ID
    let checkCount: Int
    let allowance: DailyAllowance
    let currencyCode: String
    let showsCompactAllowance: Bool
    let scrollToTop: @MainActor () -> Void
    let openSettings: @MainActor () -> Void
    let openCharts: @MainActor () -> Void
    let openCheckList: @MainActor () -> Void

    var body: some ToolbarContent {
        ToolbarItem(placement: .principal) {
            CompactAllowancePill(
                allowance: allowance,
                currencyCode: currencyCode,
                isVisible: showsCompactAllowance,
                onTap: scrollToTop
            )
        }

        ToolbarItem(placement: .topBarLeading) {
            Button("Settings", systemImage: "person.crop.circle", action: openSettings)
                // Voice Control: say what the icon looks like, not only its name.
                .accessibilityInputLabels([Text("Settings"), Text("Profile"), Text("Account")])
        }
        .matchedTransitionSource(id: ZoomSource.settings, in: zoom)

        ToolbarItem(placement: .topBarTrailing) {
            Button(action: openCharts) { Label { Text("Charts") } icon: { Image.app("chart.bar") } }
                .accessibilityInputLabels([Text("Charts"), Text("Spending"), Text("Graphs")])
        }
        .matchedTransitionSource(id: ZoomSource.charts, in: zoom)

        ToolbarItem(placement: .topBarTrailing) {
            Button("Check list", systemImage: "tray", action: openCheckList)
                .symbolEffect(.bounce, value: checkCount)
                .accessibilityValue(Text("\(checkCount) to check"))
                .accessibilityInputLabels([Text("Check list"), Text("Inbox"), Text("Tray")])
                // The badge goes on the item's content, not on the ToolbarItem.
                .badge(checkCount)
        }
        .visibilityPriority(.high)
        .matchedTransitionSource(id: ZoomSource.checkList, in: zoom)
    }
}

/// Appears in the navigation bar once Today's hero amount scrolls past the top edge.
/// Keeps the inline "Today" title suppressed even while hidden.
private struct CompactAllowancePill: View {
    let allowance: DailyAllowance
    let currencyCode: String
    let isVisible: Bool
    let onTap: @MainActor () -> Void
    @Environment(\.locale) private var locale
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Button(action: onTap) {
            HStack(spacing: 6) {
                Circle()
                    .fill(allowance.isOver ? Palette.over : Palette.violet)
                    .frame(width: 6, height: 6)
                    .accessibilityHidden(true)

                Text(pillText)
                    .font(.medeo(14, weight: .semibold, relativeTo: .subheadline))
                    .foregroundStyle(allowance.isOver ? Palette.over : Palette.ink)
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
                    .rollingNumber(allowance.remainingToday)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
            .background(Palette.paper, in: .capsule)
        }
        .buttonStyle(.plain)
        .opacity(isVisible ? 1 : 0)
        .scaleEffect(isVisible || reduceMotion ? 1 : 0.88)
        .blur(radius: isVisible || reduceMotion ? 0 : 4)
        .animation(.appSmooth, value: isVisible)
        .animation(.appSmooth, value: allowance.isOver)
        .allowsHitTesting(isVisible)
        .accessibilityHidden(!isVisible)
        .accessibilityLabel(allowance.isOver ? Text("Over today by \(amountText)") : Text("\(amountText) left today"))
        .accessibilityHint(Text("Scrolls to top"))
    }

    private var amountText: String {
        Money(minorUnits: Int(clamping: allowance.remainingToday.magnitude), currencyCode: currencyCode).formatted(locale: locale)
    }

    private var pillText: LocalizedStringResource {
        allowance.isOver ? "\(amountText) over" : "\(amountText) left"
    }
}
