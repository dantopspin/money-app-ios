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
}
