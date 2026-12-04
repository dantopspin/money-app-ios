import StoreKit
import SwiftUI

/// The terms App Review requires next to a subscription button: price, period,
/// auto-renewal, how to cancel, Restore, Terms and Privacy.
struct SubscriptionTerms: View {
    let product: Product?
    let trialDays: Int?
    @Environment(PurchaseManager.self) private var purchases
    @State private var isRestoring = false
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if let product {
                Text(renewalText(for: product))
                    .font(.caption)
                    .lineHeight(.multiple(factor: Metrics.readingLineHeight))
                    .foregroundStyle(Palette.iron)
                    .fixedSize(horizontal: false, vertical: true)
            }
            let layout = dynamicTypeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8)) : AnyLayout(HStackLayout(spacing: 16))
            layout {
                Button("Restore purchases") {
                    Task {
                        isRestoring = true
                        await purchases.restore()
                        isRestoring = false
                    }
                }
                .disabled(isRestoring)
                .frame(minHeight: Metrics.minTapTarget)
                Link("Terms", destination: LegalLinks.terms)
                    .frame(minHeight: Metrics.minTapTarget)
                Link("Privacy", destination: LegalLinks.privacy)
                    .frame(minHeight: Metrics.minTapTarget)
            }
            .font(.caption)
            .tint(Palette.violetText)
        }
    }

    private func renewalText(for product: Product) -> String {
        if let trialDays {
            String(localized: "Free for \(inflected("^[\(trialDays) day](inflect: true)")), then \(product.displayPrice) \(product.periodText). Renews automatically until you cancel in Settings › Apple Account › Subscriptions, at least 24 hours before the period ends.")
        } else {
            String(localized: "\(product.displayPrice) \(product.periodText). Renews automatically until you cancel in Settings › Apple Account › Subscriptions, at least 24 hours before the period ends.")
        }
    }
}
