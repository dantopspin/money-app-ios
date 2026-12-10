import SwiftUI

/// Shares the tab bar's bottom accessory with Undo (Undo wins): what didn't
/// work, and Try again. Read out by VoiceOver when it appears.
struct NoticeAccessory: View {
    let notice: StatusNotice
    @Environment(MoneyStore.self) private var store
    @Environment(\.locale) private var locale

    var body: some View {
        HStack {
            Label {
                Text(notice.message)
                    .font(.medeo(15, weight: .medium, relativeTo: .subheadline))
                    .lineLimit(2)
            } icon: {
                Image.app(notice.systemImage)
                    .foregroundStyle(Palette.careText)
            }

            Spacer()

            if notice.isRetryable {
                Button("Try again") {
                    store.clearNotice()
                    Task { await retry() }
                }
                .font(.medeo(15, weight: .semibold, relativeTo: .subheadline))
                .frame(minHeight: Metrics.minTapTarget)
            } else {
                Button("OK") { store.clearNotice() }
                    .font(.medeo(15, weight: .semibold, relativeTo: .subheadline))
                    .frame(minHeight: Metrics.minTapTarget)
            }
        }
        .task(id: notice) {
            AccessibilityNotification.Announcement(AppLanguage.localized(notice.message, locale: locale)).post()
        }
    }

    private func retry() async {
        switch notice {
        case .ratesFailed:
            guard !store.isRefreshingExchangeRates else { return }
            if !(await store.refreshRates(force: true)) { store.post(.ratesFailed) }
        case .syncFailed:
            await store.syncSharedPlan()
            if store.sharing.lastError != nil { store.post(.syncFailed) }
        case .sharedCurrencyMismatch, .paymentNeedsMatchingCard:
            break
        }
    }
}
