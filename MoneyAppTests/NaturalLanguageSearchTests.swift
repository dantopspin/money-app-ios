import Foundation
import Testing
@testable import MoneyApp

@MainActor
struct NaturalLanguageSearchTests {
    private var calendar: Calendar {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = .gmt
        return c
    }

    private var now: Date { Date(timeIntervalSince1970: 1_800_000_000) }

    @Test func parsesEnglishRussianAndKazakhQueries() {
        // English: category + amount + date + merchant
        let en = NaturalLanguageSearchParser.parse("coffee over 5 last week Starbucks", now: now, calendar: calendar)
        #expect(en.conditions.contains { if case .category(.eatingOut) = $0 { return true }; return false })
        #expect(en.conditions.contains { if case .amount(.greaterThan(5)) = $0 { return true }; return false })
        #expect(en.conditions.contains { if case .dateRange = $0 { return true }; return false })
        #expect(en.remainingText == "Starbucks")

        // Russian: category + amount + currency + date
        let ru = NaturalLanguageSearchParser.parse("такси больше 2000 KZT вчера", now: now, calendar: calendar)
        #expect(ru.conditions.contains { if case .category(.transport) = $0 { return true }; return false })
        #expect(ru.conditions.contains { if case .amount(.greaterThan(2000)) = $0 { return true }; return false })
        #expect(ru.conditions.contains { if case .currency("KZT") = $0 { return true }; return false })
        #expect(ru.conditions.contains { if case .dateRange = $0 { return true }; return false })

        // Kazakh: category + amount + date + transaction type
        let kk = NaturalLanguageSearchParser.parse("азық-түлік 5000-нан көп бүгін", now: now, calendar: calendar)
        #expect(kk.conditions.contains { if case .category(.groceries) = $0 { return true }; return false })
        #expect(kk.conditions.contains { if case .amount(.greaterThan(5000)) = $0 { return true }; return false })
        #expect(kk.conditions.contains { if case .dateRange = $0 { return true }; return false })

        // Ordinary keyword search produces no false conditions
        let plain = NaturalLanguageSearchParser.parse("Magnum", now: now, calendar: calendar)
        #expect(plain.conditions.isEmpty)
        #expect(plain.remainingText == "Magnum")
    }

    @Test func storeDaySectionsFiltersWithNaturalLanguageAndRespectsDismissedConditions() {
        let gbpCard = Card(name: "GBP", currencyCode: "GBP", tint: .violet, openingBalance: 100_000)
        let usdCard = Card(name: "USD", currencyCode: "USD", tint: .ocean, openingBalance: 50_000)
        let p1 = Payment(amount: Money(minorUnits: 6_000, currencyCode: "GBP"), category: .eatingOut, cardID: gbpCard.id, note: "Dinner", date: now)
        let p2 = Payment(amount: Money(minorUnits: 450, currencyCode: "GBP"), category: .eatingOut, cardID: gbpCard.id, note: "Latte", date: now)
        let p3 = Payment(amount: Money(minorUnits: 8_000, currencyCode: "USD"), category: .shopping, cardID: usdCard.id, note: "Shoes", date: now)

        let plan = SpendingPlan(limit: Money(minorUnits: 100_000, currencyCode: "GBP"), start: now.addingTimeInterval(-86_400), end: now.addingTimeInterval(13 * 86_400))
        let store = MoneyStore(snapshot: MoneySnapshot(cards: [gbpCard, usdCard], payments: [p1, p2, p3], bills: [], plan: plan, checkItems: []), now: now, calendar: calendar)

        let parsed = NaturalLanguageSearchParser.parse("coffee over 10", now: now, calendar: calendar)
        let filtered = store.daySections(matching: parsed.remainingText, filter: .all, naturalFilter: parsed.filter())
        let matchedIDs = filtered.flatMap(\.payments).map(\.id)
        #expect(matchedIDs == [p1.id])

        // Dismissing the amount condition brings back both eatingOut items
        let amountID = parsed.conditions.first { if case .amount = $0 { return true }; return false }!.id
        let relaxed = store.daySections(matching: parsed.remainingText, filter: .all, naturalFilter: parsed.filter(excluding: [amountID]))
        #expect(Set(relaxed.flatMap(\.payments).map(\.id)) == Set([p1.id, p2.id]))
    }
}
