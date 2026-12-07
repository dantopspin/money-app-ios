import SwiftUI

/// One policy for all advertised Pro features. The UI is advisory; paid operations
/// independently verify StoreKit at their execution boundary.
enum ProFeature: CaseIterable {
    case receipt, applePayCapture, additionalCards

    @MainActor
    func allows(isPro: Bool, cardCount: Int = 0) -> Bool {
        switch self {
        case .receipt, .applePayCapture: isPro
        case .additionalCards: PurchaseManager.canCreateCard(existingCount: cardCount, isPro: isPro)
        }
    }
}

/// Replace locked content with the existing paywall. A verified purchase updates the
/// shared observable manager and immediately restores the requested content.
struct ProFeatureGate<Content: View>: View {
    @Environment(PurchaseManager.self) private var purchases
    @Environment(MoneyStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    let feature: ProFeature
    var requiresPro = true
    var forceLocked = false
    var onUnlocked: @MainActor () -> Void = {}
    @ViewBuilder var content: () -> Content

    private var allowed: Bool {
        !requiresPro || (!forceLocked && feature.allows(isPro: purchases.isPro, cardCount: store.cards.count))
    }

    var body: some View {
        Group {
            if allowed {
                content()
            } else {
                ProPlansView(onClose: {
                    if feature.allows(isPro: purchases.isPro, cardCount: store.cards.count) {
                        onUnlocked()
                    } else {
                        dismiss()
                    }
                }, cardLimit: feature == .additionalCards)
            }
        }
        .onChange(of: purchases.isPro) { _, pro in
            if pro { onUnlocked() }
        }
    }
}
