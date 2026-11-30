import StoreKit
import SwiftUI

/// Plan status, subscribe (Apple's SubscriptionStoreView), restore and manage.
struct SubscriptionSection: View {
    @Environment(PurchaseManager.self) private var purchases
    @State private var isManagePresented = false
    @State private var isRestoring = false

    var body: some View {
        Section {
            if purchases.isPro {
                Label("Pro is on", systemImage: "checkmark.seal.fill")
                    .foregroundStyle(Palette.ok)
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
                Task {
                    isRestoring = true
                    await purchases.restore()
                    isRestoring = false
                }
            }
            .disabled(isRestoring)
        } header: {
            SettingsHeader("Subscription")
        }
        .manageSubscriptionsSheet(isPresented: $isManagePresented)
    }

}
