import Foundation
import Observation
import StoreKit

/// StoreKit 2 subscriptions and lifetime access. Prices come from
/// the App Store (or `Products.storekit` when running from Xcode), never hard-coded.
@MainActor
@Observable
final class PurchaseManager {
    /// Must match the product IDs in App Store Connect and `Products.storekit`.
    static let yearlyID = "com.dantopspin.moneyapp.pro.yearly"
    static let monthlyID = "com.dantopspin.moneyapp.pro.monthly"
    static let welcomeID = "pro.annual.welcome"
    static let lifetimeID = "pro.lifetime"
    static let productIDs = [yearlyID, monthlyID, welcomeID, lifetimeID]

    /// Creation only: expiry never prevents use or editing of existing cards.
    static func canCreateCard(existingCount: Int, isPro: Bool) -> Bool {
        isPro || existingCount < 2
    }

    enum LoadState: Equatable {
        case idle, loading, loaded, failed
    }

    private(set) var products: [Product] = []
    private(set) var loadState: LoadState = .idle
    private(set) var isPro = false
    private(set) var isLifetime = false
    private(set) var hasSubscription = false

    @ObservationIgnored private var updatesTask: Task<Void, Never>?

    init() {
        // Renewals, refunds, Ask to Buy approvals and purchases made on other devices.
        updatesTask = Task { [weak self] in
            for await result in Transaction.updates {
                await self?.process(result)
            }
        }
    }

    var yearly: Product? { products.first { $0.id == Self.yearlyID } }
    var monthly: Product? { products.first { $0.id == Self.monthlyID } }

    func product(id: String) -> Product? {
        products.first { $0.id == id }
    }

    func load() async {
        guard loadState != .loading else { return }
        loadState = .loading
        // Entitlements are independent of the product catalog and its network latency.
        await refreshEntitlements()
        do {
            let loaded = try await Product.products(for: Self.productIDs)
            products = Self.productIDs.compactMap { id in loaded.first { $0.id == id } }
            loadState = products.isEmpty ? .failed : .loaded
        } catch {
            loadState = .failed
        }
        await refreshEntitlements()
    }

    /// Handles the result of SwiftUI's `purchase` action. Returns true once Pro is unlocked.
    func handle(_ result: Product.PurchaseResult) async -> Bool {
        switch result {
        case .success(let verification):
            await process(verification)
            return isPro
        case .userCancelled, .pending:
            return false
        @unknown default:
            return false
        }
    }

    /// Keep existing verified access if sync fails; let the caller report the error.
    func restoreWithFeedback() async throws {
        try await AppStore.sync()
        await refreshEntitlements()
    }

    func restore() async {
        try? await restoreWithFeedback()
    }

    /// Shared policy for UI and execution boundaries. Never trusts cached UI state.
    static func allowsPro(productID: String, expirationDate: Date?, revocationDate: Date?, isUpgraded: Bool, now: Date = .now) -> Bool {
        guard productIDs.contains(productID), revocationDate == nil, !isUpgraded else { return false }
        if productID == lifetimeID { return expirationDate == nil }
        return expirationDate.map { $0 > now } ?? false
    }

    static func hasActiveProEntitlement() async -> Bool {
        for await result in Transaction.currentEntitlements {
            guard case .verified(let transaction) = result else { continue }
            if allowsPro(productID: transaction.productID, expirationDate: transaction.expirationDate,
                         revocationDate: transaction.revocationDate, isUpgraded: transaction.isUpgraded) {
                return true
            }
        }
        return false
    }

    /// Production callers use the default StoreKit lookup. The injected lookup
    /// permits deterministic boundary tests without changing global purchase state.
    static func requireActivePro(lookup: @MainActor () async -> Bool = { await hasActiveProEntitlement() }) async throws {
        guard await lookup() else { throw ProAccessError.subscriptionRequired }
    }

    func refreshEntitlements() async {
        var lifetime = false
        var subscription = false
        for await result in Transaction.currentEntitlements {
            guard case .verified(let transaction) = result else { continue }
            if Self.allowsPro(productID: transaction.productID, expirationDate: transaction.expirationDate,
                              revocationDate: transaction.revocationDate, isUpgraded: transaction.isUpgraded) {
                if transaction.productID == Self.lifetimeID { lifetime = true }
                else { subscription = true }
            }
        }
        isLifetime = lifetime
        hasSubscription = subscription
        isPro = lifetime || subscription
        Reminders.clearLegacyTrialReminder()
    }

    /// Only verified transactions unlock anything; every transaction is finished.
    private func process(_ result: VerificationResult<Transaction>) async {
        if case .verified(let transaction) = result {
            await transaction.finish()
        }
        await refreshEntitlements()
    }
}


enum ProAccessError: LocalizedError {
    case subscriptionRequired

    var errorDescription: String? { String(localized: "Money Pro is required.") }
}
