import Foundation
import Testing
@testable import MoneyApp

@MainActor
struct EntitlementGatingTests {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)

    private func entitlement(expiration: Date?, revoked: Date? = nil, upgraded: Bool = false, productID: String = PurchaseManager.monthlyID) -> Bool {
        PurchaseManager.allowsPro(productID: productID, expirationDate: expiration,
                                  revocationDate: revoked, isUpgraded: upgraded, now: now)
    }

    private func assertBlocked(_ allowed: Bool) async {
        do {
            try await CatchApplePayIntent.authorizeCapture(lookup: { allowed })
            Issue.record("Apple Pay capture unexpectedly authorized")
        } catch ProAccessError.subscriptionRequired {
            // Expected: no payment write may follow this guard.
        } catch {
            Issue.record("Unexpected Apple Pay error: \(error)")
        }
        do {
            try await ReceiptReader.authorizeScan(lookup: { allowed })
            Issue.record("Receipt scanning unexpectedly authorized")
        } catch ProAccessError.subscriptionRequired {
            // Expected: no OCR may follow this guard.
        } catch {
            Issue.record("Unexpected receipt error: \(error)")
        }
    }

    @Test("Active Pro authorizes both execution guards")
    func active() async throws {
        let allowed = entitlement(expiration: now.addingTimeInterval(3600))
        #expect(allowed)
        try await CatchApplePayIntent.authorizeCapture(lookup: { allowed })
        try await ReceiptReader.authorizeScan(lookup: { allowed })
    }

    @Test("Absent entitlement blocks both execution guards")
    func absent() async {
        await assertBlocked(false)
        #expect(!entitlement(expiration: nil))
    }

    @Test("Expired entitlement blocks both execution guards")
    func expired() async {
        let allowed = entitlement(expiration: now)
        #expect(!allowed)
        await assertBlocked(allowed)
    }

    @Test("Revoked entitlement blocks both execution guards")
    func revoked() async {
        let allowed = entitlement(expiration: now.addingTimeInterval(3600), revoked: now)
        #expect(!allowed)
        await assertBlocked(allowed)
    }

    @Test("Upgraded and unrelated products do not unlock Pro")
    func invalidProducts() async {
        let expiration = now.addingTimeInterval(3600)
        let upgraded = entitlement(expiration: expiration, upgraded: true)
        let unrelated = entitlement(expiration: expiration, productID: "unrelated")
        #expect(!upgraded)
        #expect(!unrelated)
        await assertBlocked(upgraded)
        await assertBlocked(unrelated)
    }
    @Test func lifetimeActive() async throws {
        let allowed = entitlement(expiration: nil, productID: PurchaseManager.lifetimeID)
        #expect(allowed)
        try await CatchApplePayIntent.authorizeCapture(lookup: { allowed })
        try await ReceiptReader.authorizeScan(lookup: { allowed })
    }

    @Test func lifetimeRevoked() async {
        let allowed = entitlement(expiration: nil, revoked: now, productID: PurchaseManager.lifetimeID)
        #expect(!allowed)
        await assertBlocked(allowed)
    }

    @Test func welcomeAnnualActive() {
        #expect(entitlement(expiration: now.addingTimeInterval(3600), productID: PurchaseManager.welcomeID))
        #expect(!entitlement(expiration: now, productID: PurchaseManager.welcomeID))
    }

    @Test func freeCardCreationLimit() {
        #expect(PurchaseManager.canCreateCard(existingCount: 0, isPro: false))
        #expect(PurchaseManager.canCreateCard(existingCount: 1, isPro: false))
        #expect(!PurchaseManager.canCreateCard(existingCount: 2, isPro: false))
        #expect(!PurchaseManager.canCreateCard(existingCount: 3, isPro: false))
        #expect(PurchaseManager.canCreateCard(existingCount: 3, isPro: true))
        let lifetime = entitlement(expiration: nil, productID: PurchaseManager.lifetimeID)
        #expect(PurchaseManager.canCreateCard(existingCount: 3, isPro: lifetime))
    }
    @Test func expiredProKeepsExistingCardsUsable() {
        let store = MoneyStore.sample()
        let card = Card(name: "Third", currencyCode: store.currencyCode, tint: .violet, openingBalance: 10000)
        store.upsertCard(card)
        let existingCount = store.cards.count
        #expect(existingCount >= 3)
        #expect(!PurchaseManager.canCreateCard(existingCount: existingCount, isPro: false))
        var edited = card
        edited.name = "Renamed"
        store.upsertCard(edited)
        #expect(store.card(id: card.id)?.name == "Renamed")
        let payment = Payment(amount: Money(minorUnits: 100, currencyCode: card.currencyCode), category: .groceries, cardID: card.id)
        let saved = store.save(payment)
        #expect(saved)
        #expect(store.cards.count == existingCount)
    }
    @Test func allFeaturePoliciesReactToEntitlementChanges() {
        for feature in ProFeature.allCases {
            #expect(!feature.allows(isPro: false, cardCount: 2))
            #expect(feature.allows(isPro: true, cardCount: 2))
            #expect(!feature.allows(isPro: false, cardCount: 2))
        }
        #expect(ProFeature.additionalCards.allows(isPro: false, cardCount: 1))
    }

    @Test func userCardMutationRequiresVerifiedAccess() async throws {
        let store = MoneyStore.sample()
        let first = Card(name: "Extra A", currencyCode: store.currencyCode, tint: .violet, openingBalance: 100)
        while store.cards.count < 2 {
            try await store.saveCardWithEntitlement(Card(name: "Free", currencyCode: store.currencyCode, tint: .violet, openingBalance: 100), lookup: { false })
        }
        let count = store.cards.count
        do {
            try await store.saveCardWithEntitlement(first, lookup: { false })
            Issue.record("Free user created a paid card")
        } catch ProAccessError.subscriptionRequired {}
        #expect(store.cards.count == count)
        try await store.saveCardWithEntitlement(first, lookup: { true })
        #expect(store.cards.count == count + 1)
        var edited = first
        edited.name = "Still available"
        try await store.saveCardWithEntitlement(edited, lookup: { false })
        #expect(store.card(id: first.id)?.name == "Still available")
        #expect(store.cards.count == count + 1)
    }

    @Test func monthlyAnnualWelcomeAndLifetimeUnlockEveryFeature() {
        for id in PurchaseManager.productIDs {
            let expiration = id == PurchaseManager.lifetimeID ? nil : now.addingTimeInterval(3600)
            let active = entitlement(expiration: expiration, productID: id)
            for feature in ProFeature.allCases {
                #expect(feature.allows(isPro: active, cardCount: 2))
            }
        }
    }

    @Test func externalFinancialDisclosureRespectsBothPrivacyPreferences() throws {
        let name = "external-finance-privacy-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        for lock in [false, true] {
            for masked in [false, true] {
                defaults.set(lock, forKey: AppLock.storageKey)
                defaults.set(masked, forKey: "today.maskBalances")
                #expect(ExternalFinancePrivacy.allowsDisclosure(defaults: defaults) == (!lock && !masked))
            }
        }
    }

}
