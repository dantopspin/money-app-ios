import Foundation
import Testing
@testable import MoneyApp

@MainActor
struct FavoritePaymentTests {
    @Test func independentTemplateRoundTripsAndSurvivesHistoryRemoval() throws {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let card = Card(name: "Cash", currencyCode: "GBP", tint: .violet, openingBalance: 10000)
        var snapshot = MoneySnapshot.empty(currencyCode: "GBP", now: now, calendar: .current)
        snapshot.cards = [card]
        let store = MoneyStore(snapshot: snapshot, now: now)
        let favorite = FavoritePayment(note: "Coffee", amount: Money(minorUnits: 450, currencyCode: "GBP"), category: .eatingOut)
        #expect(store.saveFavorite(favorite))
        #expect(store.payments.isEmpty)
        #expect(store.favoriteQuickLogItems(for: card).first?.template.amount == favorite.amount)
        #expect(!store.saveFavorite(FavoritePayment(note: " coffee ", amount: favorite.amount, category: favorite.category)))
        let restored = try JSONDecoder().decode(MoneySnapshot.self, from: JSONEncoder().encode(store.snapshot))
        #expect(restored.favoritePayments == [favorite])
        var changed = favorite
        changed.amount = Money(minorUnits: 500, currencyCode: "GBP")
        #expect(store.saveFavorite(changed))
        #expect(store.favoritePayments == [changed])
        #expect(store.removeFavorite(id: favorite.id))
        #expect(store.favoritePayments.isEmpty)
        #expect(store.payments.isEmpty)
    }

    @Test func invalidCurrencyAndAmountRejected() {
        let card = Card(name: "Cash", currencyCode: "GBP", tint: .violet, openingBalance: 10000)
        var snapshot = MoneySnapshot.empty(currencyCode: "GBP", now: .now, calendar: .current)
        snapshot.cards = [card]
        let store = MoneyStore(snapshot: snapshot)
        #expect(!store.saveFavorite(FavoritePayment(note: "Coffee", amount: Money(minorUnits: 0, currencyCode: "GBP"), category: .eatingOut)))
        #expect(!store.saveFavorite(FavoritePayment(note: "Coffee", amount: Money(minorUnits: 500, currencyCode: "USD"), category: .eatingOut)))
    }

    @Test func legacySnapshotAndEraseDoNotRetainFavorites() throws {
        let snapshot = MoneySnapshot.empty(currencyCode: "GBP", now: .now, calendar: .current)
        var json = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(snapshot)) as? [String: Any])
        json.removeValue(forKey: "favoritePayments")
        json["version"] = 8
        let legacy = try JSONDecoder().decode(MoneySnapshot.self, from: JSONSerialization.data(withJSONObject: json))
        #expect(legacy.favoritePayments.isEmpty)
        let store = MoneyStore(snapshot: snapshot)
        try store.deleteAll()
        #expect(store.favoritePayments.isEmpty)
    }
}
