import StoreKit
import SwiftUI

/// Subscribe from Settings with Apple's own store view: it shows each plan's
/// price, length, free trial eligibility and renewal terms, handles Family
/// Sharing, Restore and the purchase sheet, and stays correct in every
/// storefront. What's yours is the marketing above it.
/// Structure from Balaji Venkatesh's MinimalPaywallView.
struct ProPlansView: View {
    @Environment(PurchaseManager.self) private var purchases
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        SubscriptionStoreView(productIDs: PurchaseManager.productIDs) {
            ProMarketing()
        }
        .subscriptionStoreControlStyle(.prominentPicker)
        .subscriptionStoreButtonLabel(.multiline)
        .storeButton(.visible, for: .restorePurchases)
        .storeButton(.visible, for: .policies)
        .subscriptionStorePolicyDestination(url: LegalLinks.terms, for: .termsOfService)
        .subscriptionStorePolicyDestination(url: LegalLinks.privacy, for: .privacyPolicy)
        .tint(Palette.violetText)
        .onInAppPurchaseCompletion { _, result in
            if case .success(let purchase) = result {
                _ = await purchases.handle(purchase)
                if purchases.isPro { dismiss() }
            }
        }
        .navigationTitle("Money Pro")
        .toolbarTitleDisplayMode(.inline)
    }
}

/// What Pro gives, one line each. The points land one after another.
private struct ProMarketing: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var shown = 0

    private let points: [(symbol: String, text: LocalizedStringResource)] = [
        ("circle.dashed", "Your daily number, with bills counted first"),
        ("person.2", "A shared plan with your partner"),
        ("creditcard", "Every card and currency in one total"),
        ("square.grid.2x2", "The Home Screen widget"),
    ]

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Know what's safe to spend, every day.")
                .font(.questionTitle)
                .foregroundStyle(Palette.ink)
                .accessibilityAddTraits(.isHeader)

            VStack(alignment: .leading, spacing: 12) {
                ForEach(points.indices, id: \.self) { index in
                    Label {
                        Text(points[index].text)
                            .font(.rowTitle)
                            .foregroundStyle(Palette.ink)
                    } icon: {
                        Image.app(points[index].symbol)
                            .foregroundStyle(Palette.violetText)
                            .symbolVariant(.fill)
                    }
                    .opacity(index < shown ? 1 : 0)
                    .offset(y: index < shown || reduceMotion ? 0 : 8)
                }
            }
        }
        .padding()
        .frame(maxWidth: .infinity, alignment: .leading)
        .task {
            guard shown < points.count else { return }
            if reduceMotion {
                shown = points.count
                return
            }
            for index in shown..<points.count {
                do {
                    try await Task.sleep(for: .seconds(index == 0 ? 0.15 : 0.12))
                } catch { return }
                guard !Task.isCancelled else { return }
                withAnimation(.appSmooth) { shown = index + 1 }
            }
        }
    }
}

#Preview {
    NavigationStack { ProPlansView() }
        .environment(PurchaseManager())
}
