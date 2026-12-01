import StoreKit
import SwiftUI

/// Plan status, subscribe (Apple's SubscriptionStoreView), restore and manage.
struct SubscriptionSection: View {
    @Environment(PurchaseManager.self) private var purchases
    @State private var isManagePresented = false
    @State private var isRestoring = false
    @State private var restoreMessage: String?

    var body: some View {
        Section {
            if purchases.isPro {
                // Green tile and icon; the words stay ink.
                Label { Text("Pro is on") } icon: { Image.app("checkmark.seal.fill") }
                    .labelStyle(SettingsRowLabelStyle(tile: Palette.ok.opacity(0.15), tint: Palette.ok))
                Button("Manage subscription") { isManagePresented = true }
            } else {
                // Apple's store view: prices, trial, renewal terms and links, always right.
                NavigationLink {
                    ProPlansView()
                } label: {
                    Label { Text("See Pro plans") } icon: { Image.app("sparkles") }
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
                            ? String(localized: "Your Pro subscription is active.")
                            : String(localized: "No active Pro subscription was found.")
                    } catch {
                        restoreMessage = String(localized: "Couldn't restore purchases. Please try again.")
                    }
                }
            }
            .disabled(isRestoring)
        } header: {
            SettingsHeader("Subscription")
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
