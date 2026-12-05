import StoreKit
import SwiftUI

/// Clear billed terms and active legal/restore controls shared by all paid plans.
struct SubscriptionTerms: View {
    let product: Product?
    var compact = false
    let onRestore: () -> Void
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    private func billingCaption(_ product: Product) -> LocalizedStringResource {
        switch product.id {
        case PurchaseManager.lifetimeID: "One-time purchase · No subscription"
        case PurchaseManager.monthlyID: "\(product.displayPrice)/month · Auto-renews until canceled"
        default: "\(product.displayPrice)/year · Auto-renews until canceled"
        }
    }

    var body: some View {
        VStack(alignment: .center, spacing: compact ? 0 : 4) {
            if let product {
                Text(billingCaption(product))
                    .font(.caption)
                    .foregroundStyle(Palette.iron)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
            }
            // One row when the words fit; otherwise stacked, so a long translation
            // ("Конфиденциальность") never breaks in the middle of a word.
            Group {
                if dynamicTypeSize.isAccessibilitySize {
                    VStack(spacing: 0) { restoreLink; legalLinks }
                } else {
                    ViewThatFits(in: .horizontal) {
                        HStack(spacing: 12) { restoreLink; legalLinks }
                        // Two rows before three, so the page keeps its height.
                        VStack(spacing: 0) {
                            restoreLink
                            HStack(spacing: 12) { legalLinks }
                        }
                        VStack(spacing: 0) { restoreLink; legalLinks }
                    }
                }
            }
            .font(.caption)
            .tint(Palette.violetText)
        }
        .frame(maxWidth: .infinity)
    }

    private var restoreLink: some View {
        Button("Restore Purchases", action: onRestore)
            .frame(minHeight: Metrics.minTapTarget)
    }

    @ViewBuilder
    private var legalLinks: some View {
        Link("Terms", destination: LegalLinks.terms)
            .frame(minHeight: Metrics.minTapTarget)
        Link("Privacy", destination: LegalLinks.privacy)
            .frame(minHeight: Metrics.minTapTarget)
    }
}
