import Foundation
import StoreKit
import StoreKitTest
import Testing
@testable import MoneyApp

@MainActor
@Suite("End-to-End StoreKit Pro Entitlement Integration", .serialized)
struct StoreKitProIntegrationTests {
    private func makeSession() throws -> SKTestSession {
        let testFile = URL(fileURLWithPath: #filePath)
        let repoRoot = testFile.deletingLastPathComponent().deletingLastPathComponent()
        let configURL = repoRoot.appending(path: "Products.storekit")
        let session = try SKTestSession(contentsOf: configURL)
        session.resetToDefaultState()
        session.disableDialogs = true
        session.clearTransactions()
        session.askToBuyEnabled = false
        return session
    }

    private func makeStore() -> MoneyStore {
        let now = Date(timeIntervalSince1970: 1_760_000_000)
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(secondsFromGMT: 0)!
        let c1 = Card(name: "Main", currencyCode: "USD", tint: .violet, openingBalance: 100_000, isSpendable: true)
        let c2 = Card(name: "Second", currencyCode: "USD", tint: .mint, openingBalance: 50_000, isSpendable: true)
        let plan = SpendingPlan(
            limit: Money(minorUnits: 100_000, currencyCode: "USD"),
            start: now,
            end: cal.date(byAdding: .day, value: 14, to: now)!,
            cycleOpeningCash: 150_000
        )
        let snapshot = MoneySnapshot(cards: [c1, c2], payments: [], bills: [], plan: plan, checkItems: [])
        return MoneyStore(
            snapshot: snapshot,
            now: now,
            calendar: cal,
            writer: SnapshotWriter(save: { _ in }, remove: {})
        )
    }

    @Test func freeToPurchasedToExpiredToRestoredLifecycleWithoutRestart() async throws {
        let session = try makeSession()
        defer { session.clearTransactions() }

        let manager = PurchaseManager()
        await manager.load()

        // 1. All 4 configured products load from Products.storekit
        #expect(manager.loadState == .loaded)
        #expect(manager.products.count == 4)
        #expect(manager.product(id: PurchaseManager.monthlyID) != nil)
        #expect(manager.product(id: PurchaseManager.yearlyID) != nil)
        #expect(manager.product(id: PurchaseManager.welcomeID) != nil)
        #expect(manager.product(id: PurchaseManager.lifetimeID) != nil)

        // 2. Free state blocks all UI gates and execution boundaries
        #expect(!manager.isPro)
        #expect(!manager.hasSubscription)
        #expect(!manager.isLifetime)
        #expect(await !PurchaseManager.hasActiveProEntitlement())
        #expect(!ProFeature.receipt.allows(isPro: manager.isPro))
        #expect(!ProFeature.applePayCapture.allows(isPro: manager.isPro))
        #expect(!ProFeature.additionalCards.allows(isPro: manager.isPro, cardCount: 2))

        let store = makeStore()
        let thirdCard = Card(name: "Travel", currencyCode: "USD", tint: .ocean, openingBalance: 25_000, isSpendable: true)
        await #expect(throws: ProAccessError.self) {
            try await store.saveCardWithEntitlement(thirdCard)
        }
        await #expect(throws: ProAccessError.self) {
            try await ReceiptReader.authorizeScan()
        }
        await #expect(throws: ProAccessError.self) {
            try await CatchApplePayIntent.authorizeCapture()
        }
        await #expect(throws: ProAccessError.self) {
            try await CatchBankAlertIntent.execute(
                message: "Purchase $12.50 at Starbucks",
                store: store,
                hasFinishedOnboarding: true
            )
        }

        // 3. Purchase Monthly via StoreKit 2 -> unlocks immediately without restarting
        let monthlyProduct = try #require(manager.product(id: PurchaseManager.monthlyID))
        let monthlyResult = try await monthlyProduct.purchase()
        #expect(await manager.handle(monthlyResult))
        #expect(manager.isPro)
        #expect(manager.hasSubscription)
        #expect(!manager.isLifetime)
        #expect(await PurchaseManager.hasActiveProEntitlement())
        #expect(ProFeature.receipt.allows(isPro: manager.isPro))
        #expect(ProFeature.applePayCapture.allows(isPro: manager.isPro))
        #expect(ProFeature.additionalCards.allows(isPro: manager.isPro, cardCount: 2))

        // Execution boundaries now succeed against real StoreKit entitlements
        try await ReceiptReader.authorizeScan()
        try await CatchApplePayIntent.authorizeCapture()
        try await store.saveCardWithEntitlement(thirdCard)
        #expect(store.cards.count == 3)
        try await CatchBankAlertIntent.execute(
            message: "Purchase $12.50 at Starbucks",
            store: store,
            hasFinishedOnboarding: true
        )
        #expect(store.checkItems.count == 1)

        // 4. Disable auto-renew + expire subscription -> re-locks immediately without restarting, while existing 3rd card stays usable
        if let activeTx = session.allTransactions().first(where: { $0.productIdentifier == PurchaseManager.monthlyID }) {
            try session.disableAutoRenewForTransaction(identifier: activeTx.identifier)
        }
        try session.expireSubscription(productIdentifier: PurchaseManager.monthlyID)
        await waitForEntitlement(manager, expectedPro: false)
        #expect(!manager.isPro)
        #expect(!manager.hasSubscription)
        #expect(await !PurchaseManager.hasActiveProEntitlement())
        #expect(!ProFeature.receipt.allows(isPro: manager.isPro))
        #expect(!ProFeature.additionalCards.allows(isPro: manager.isPro, cardCount: 3))

        await #expect(throws: ProAccessError.self) {
            try await ReceiptReader.authorizeScan()
        }
        // Existing 3rd card remains editable and usable for payments
        var editedThird = thirdCard
        editedThird.name = "Travel Renamed"
        try await store.saveCardWithEntitlement(editedThird)
        #expect(store.card(id: thirdCard.id)?.name == "Travel Renamed")

        // 5. Repurchase Annual & verify entitlement restores cleanly
        let yearlyProduct = try #require(manager.product(id: PurchaseManager.yearlyID))
        let yearlyResult = try await yearlyProduct.purchase()
        #expect(await manager.handle(yearlyResult))
        #expect(manager.isPro)
        #expect(manager.hasSubscription)
    }

    private func waitForEntitlement(_ manager: PurchaseManager, expectedPro: Bool) async {
        for _ in 0..<60 {
            await manager.refreshEntitlements()
            if manager.isPro == expectedPro { return }
            try? await Task.sleep(for: .milliseconds(100))
        }
    }

    @Test func welcomeAnnualAndLifetimePurchaseAndRevocation() async throws {
        let session = try makeSession()
        defer { session.clearTransactions() }

        let manager = PurchaseManager()
        await manager.load()

        // Welcome Annual unlocks subscription Pro
        let welcomeProduct = try #require(manager.product(id: PurchaseManager.welcomeID))
        let welcomeResult = try await welcomeProduct.purchase()
        #expect(await manager.handle(welcomeResult))
        #expect(manager.isPro)
        #expect(manager.hasSubscription)
        #expect(!manager.isLifetime)

        if let welcomeTx = session.allTransactions().first(where: { $0.productIdentifier == PurchaseManager.welcomeID }) {
            try session.disableAutoRenewForTransaction(identifier: welcomeTx.identifier)
        }
        try session.expireSubscription(productIdentifier: PurchaseManager.welcomeID)
        await waitForEntitlement(manager, expectedPro: false)
        #expect(!manager.isPro)

        // Lifetime unlocks lifetime Pro
        let lifetimeProduct = try #require(manager.product(id: PurchaseManager.lifetimeID))
        let lifetimeResult = try await lifetimeProduct.purchase()
        #expect(await manager.handle(lifetimeResult))
        #expect(manager.isPro)
        #expect(manager.isLifetime)
        #expect(await PurchaseManager.hasActiveProEntitlement())

        // Refunding/revoking Lifetime immediately revokes Pro access
        let tx = try #require(session.allTransactions().first(where: { $0.productIdentifier == PurchaseManager.lifetimeID }))
        try session.refundTransaction(identifier: tx.identifier)
        await waitForEntitlement(manager, expectedPro: false)
        #expect(!manager.isPro)
        #expect(!manager.isLifetime)
        #expect(await !PurchaseManager.hasActiveProEntitlement())
    }

    @Test func cancellationPendingAndRestoreNeverGrantStalePro() async throws {
        let session = try makeSession()
        defer { session.clearTransactions() }

        let manager = PurchaseManager()
        await manager.load()

        // Explicit cancellation and pending results never unlock Pro
        #expect(await !manager.handle(.userCancelled))
        #expect(await !manager.handle(.pending))
        #expect(!manager.isPro)
        #expect(await !PurchaseManager.hasActiveProEntitlement())

        // Clearing transactions (no active purchase) + refresh leaves Pro false
        session.clearTransactions()
        await manager.refreshEntitlements()
        #expect(!manager.isPro)
        #expect(!manager.isLifetime)
        #expect(!manager.hasSubscription)
    }
}
