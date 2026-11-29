import StoreKit
import SwiftUI

/// Plan status, subscribe, restore and manage. Prices come from StoreKit.
struct SubscriptionSection: View {
    @Environment(PurchaseManager.self) private var purchases
    @Environment(\.purchase) private var purchase
    @State private var isManagePresented = false
    @State private var isRestoring = false

    var body: some View {
        Section {
            if purchases.isPro {
                Label("Pro is on", systemImage: "checkmark.seal.fill")
                    .foregroundStyle(Palette.ok)
                Button("Manage subscription") { isManagePresented = true }
            } else {
                ForEach(purchases.products, id: \.id) { product in
                    Button {
                        Task { await buy(product) }
                    } label: {
                        LabeledContent(product.displayName, value: "\(product.displayPrice) \(product.periodText)")
                    }
                    .tint(Palette.ink)
                }
                if purchases.loadState == .failed {
                    Button("Couldn't load prices. Try again") { Task { await purchases.load() } }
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
            Text("Subscription")
        }
        .manageSubscriptionsSheet(isPresented: $isManagePresented)
    }

    private func buy(_ product: Product) async {
        guard let result = try? await purchase(product) else { return }
        _ = await purchases.handle(result)
    }
}
