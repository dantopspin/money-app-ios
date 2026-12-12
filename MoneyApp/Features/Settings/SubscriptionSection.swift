import StoreKit
import SwiftUI

/// Plan status, direct purchase, restore and manage.
struct SubscriptionSection: View {
    @Environment(PurchaseManager.self) private var purchases
    @Environment(\.locale) private var locale
    @AppStorage("recap.hideProTip") private var hideProTip = false
    @AppStorage("recap.pauseProUntil") private var pauseProUntil = 0.0
    @State private var isManagePresented = false
    @State private var isRestoring = false
    @State private var restoreMessage: String?

    var body: some View {
        Section {
            if purchases.isPro {
                // Green tile and icon; the words stay ink.
                Label { Text(purchases.isLifetime ? "Lifetime Pro is on" : "Pro is on") } icon: { Image.app("checkmark.seal.fill") }
                    .labelStyle(SettingsRowLabelStyle(tile: Palette.ok.opacity(0.15), tint: Palette.ok))
                if purchases.isLifetime && purchases.hasSubscription {
                    Text("You also have an active subscription. Check renewal settings with Apple.")
                        .font(.rowDetail)
                        .foregroundStyle(Palette.iron)
                }
                if purchases.hasSubscription {
                    Button("Manage subscription") { isManagePresented = true }
                }
            } else {
                Text("Free includes manual entry and two accounts. Existing accounts remain available if Pro ends.")
                    .font(.rowDetail)
                    .foregroundStyle(Palette.iron)
                NavigationLink {
                    ProPlansView().nativeInteractivePop()
                } label: {
                    Label { Text("See Pro plans") } icon: { Image.app("sparkles") }
                }
            }
            if !purchases.isPro && (hideProTip || pauseProUntil > Date.now.timeIntervalSince1970) {
                Button("Show Pro tips in recaps again") {
                    hideProTip = false
                    pauseProUntil = 0
                }
            }
            Button("Restore purchases") {
                guard !isRestoring else { return }
                isRestoring = true
                Task {
                    defer { isRestoring = false }
                    do {
                        try await purchases.restoreWithFeedback()
                        restoreMessage = purchases.isPro
                            ? AppLanguage.localized("Your Pro access is active.", locale: locale)
                            : AppLanguage.localized("No active Pro purchase was found.", locale: locale)
                    } catch {
                        restoreMessage = AppLanguage.localized("Couldn't restore purchases. Please try again.", locale: locale)
                    }
                }
            }
            .disabled(isRestoring)
        } header: {
            SettingsHeader("Membership")
        }
        .manageSubscriptionsSheet(isPresented: $isManagePresented)
        .alert("Restore purchases", isPresented: Binding(
            get: { restoreMessage != nil },
            set: { if !$0 { restoreMessage = nil } }
        )) {
            Button("OK", role: .cancel) { restoreMessage = nil }
        } message: {
            Text(restoreMessage ?? "")
        }
    }

}
