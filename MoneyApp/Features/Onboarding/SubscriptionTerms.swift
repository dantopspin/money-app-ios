import StoreKit
import SwiftUI

/// Clear billed terms and active legal/restore controls shared by all paid plans.
struct SubscriptionTerms: View {
    let product: Product?
    var compact = false
    let onRestore: () -> Void
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        VStack(alignment: .center, spacing: compact ? 0 : 4) {
            if let product {
                Text(product.id == PurchaseManager.lifetimeID
                     ? "One-time purchase · No subscription"
                     : "Renews automatically · Cancel anytime")
                    .font(.caption)
                    .foregroundStyle(Palette.iron)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
            }
            let layout = dynamicTypeSize.isAccessibilitySize
                ? AnyLayout(VStackLayout(spacing: 0))
                : AnyLayout(HStackLayout(spacing: 12))
            layout {
                Button("Restore Purchases", action: onRestore)
                    .frame(minHeight: Metrics.minTapTarget)
                Link("Terms", destination: LegalLinks.terms)
                    .frame(minHeight: Metrics.minTapTarget)
                Link("Privacy", destination: LegalLinks.privacy)
                    .frame(minHeight: Metrics.minTapTarget)
            }
            .font(.caption)
            .tint(Palette.violetText)
        }
        .frame(maxWidth: .infinity)
    }
}
