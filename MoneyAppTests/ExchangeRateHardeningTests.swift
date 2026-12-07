import Foundation
import Testing
@testable import MoneyApp

struct ExchangeRateHardeningTests {
    @Test func invalidTablesAndFutureTimestamps() {
        let now = Date.now
        #expect(!RateTable(base: "USD", rates: ["EUR": 0], updatedAt: now).isValid(at: now))
        #expect(!RateTable(base: "USD", rates: ["EUR": 1], updatedAt: now.addingTimeInterval(3600)).isValid(at: now))
        #expect(!RateTable(base: "USD", rates: ["USD": 2], updatedAt: now).isValid(at: now))
        #expect(RateTable(base: "USD", rates: ["EUR": 1], updatedAt: now.addingTimeInterval(-86400)).isStale(at: now))
    }

    @Test func validatesProviderPayload() throws {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let data = Data(#"{"result":"success","base_code":"USD","time_last_update_unix":1800000000,"rates":{"USD":1,"KZT":500}}"#.utf8)
        let table = try ExchangeRateService.decode(data, now: now)
        #expect(table.rates["KZT"] == 500)
        let invalid = Data(#"{"result":"success","base_code":"EUR","time_last_update_unix":1800000000,"rates":{"EUR":1,"USD":1}}"#.utf8)
        #expect(throws: URLError.self) { try ExchangeRateService.decode(invalid, now: now) }
    }

    @MainActor @Test func failedAndOlderRefreshPreserveExistingTable() async {
        let store = MoneyStore.sample()
        let current = RateTable(base: "GBP", rates: ["EUR": 2], updatedAt: store.now)
        store.rates = current
        let failed = await store.refreshRates(force: true, fetch: { throw URLError(.notConnectedToInternet) })
        #expect(!failed)
        #expect(store.rates == current)
        #expect(store.exchangeRateRefreshFailed)
        let older = RateTable(base: "GBP", rates: ["EUR": 3], updatedAt: store.now.addingTimeInterval(-86400))
        let refreshed = await store.refreshRates(force: true, fetch: { older })
        #expect(!refreshed)
        #expect(store.rates == current)
        #expect(!store.isRefreshingExchangeRates)
    }

    @MainActor @Test func freshRatesDoNotRevalueHistoricalPayments() async throws {
        let store = MoneyStore.sample()
        let card = Card(name: "EUR", currencyCode: "EUR", tint: .violet, openingBalance: 100000)
        store.cards.append(card)
        store.rates = RateTable(base: "GBP", rates: ["EUR": 2], updatedAt: store.now.addingTimeInterval(-86400))
        let payment = Payment(amount: Money(minorUnits: 1000, currencyCode: "EUR"), category: .groceries, cardID: card.id, date: store.now)
        #expect(store.save(payment))
        let before = try #require(store.payments.first { $0.id == payment.id })
        let refreshed = await store.refreshRates(force: true, fetch: {
            RateTable(base: "GBP", rates: ["EUR": 4], updatedAt: store.now)
        })
        #expect(refreshed)
        let after = try #require(store.payments.first { $0.id == payment.id })
        #expect(after.planAmount == before.planAmount)
        #expect(after.planRate == before.planRate)
    }
}
