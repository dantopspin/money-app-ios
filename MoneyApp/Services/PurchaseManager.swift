import Foundation
import Observation
import StoreKit

/// StoreKit 2 subscriptions. Prices, trial length and eligibility all come from
/// the App Store (or `Products.storekit` when running from Xcode), never hard-coded.
@MainActor
@Observable
final class PurchaseManager {
    /// Must match the product IDs in App Store Connect and `Products.storekit`.
    static let yearlyID = "com.dantopspin.moneyapp.pro.yearly"
    static let monthlyID = "com.dantopspin.moneyapp.pro.monthly"
    static let productIDs = [yearlyID, monthlyID]

    enum LoadState: Equatable {
        case idle, loading, loaded, failed
    }

    private(set) var products: [Product] = []
    private(set) var loadState: LoadState = .idle
    private(set) var isPro = false
    /// New subscribers get the free week; people who already had it don't.
    private(set) var isEligibleForTrial = false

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
            if let subscription = products.first?.subscription {
                isEligibleForTrial = await subscription.isEligibleForIntroOffer
            }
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
        productIDs.contains(productID) && revocationDate == nil && !isUpgraded
            && (expirationDate.map { $0 > now } ?? false)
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
        var hasPro = false
        var trialEnds: Date?
        var trialProductName = ""
        for await result in Transaction.currentEntitlements {
            guard case .verified(let transaction) = result else { continue }
            if Self.allowsPro(productID: transaction.productID, expirationDate: transaction.expirationDate,
                              revocationDate: transaction.revocationDate, isUpgraded: transaction.isUpgraded) {
                hasPro = true
                if transaction.offer?.type == .introductory {
                    trialEnds = transaction.expirationDate
                    trialProductName = product(id: transaction.productID)?.displayName ?? String(localized: "Money Pro")
                }
            }
        }
        isPro = hasPro
        // The trial screen promises a reminder before the first charge.
        await Reminders.scheduleTrialEnding(on: trialEnds, productName: trialProductName)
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

    var errorDescription: String? { String(localized: "An active Money Pro subscription is required.") }
}
