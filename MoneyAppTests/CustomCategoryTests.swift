import Foundation
import Testing
@testable import MoneyApp

@MainActor
struct CustomCategoryTests {
    private func makeStore() -> MoneyStore {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let snapshot = MoneySnapshot.empty(currencyCode: "GBP", now: now, calendar: .current)
        return MoneyStore(snapshot: snapshot, now: now, calendar: .current)
    }

    @Test("Create, trim, rename and change icon and color without changing identity")
    func createAndUpdate() throws {
        let store = makeStore()
        let created = try store.addCategory(name: "  Pets \n", symbol: "pawprint", tint: .ink)
        #expect(created.name == "Pets")
        #expect(store.categories(isIncome: false).contains(created.category))
        let renamed = try store.updateCategory(id: created.id, name: "Animals", symbol: "heart", tint: .careText)
        #expect(renamed.id == created.id)
        #expect(renamed.category == created.category)
        #expect(renamed.name == "Animals")
        #expect(renamed.systemImage == "heart")
        #expect(renamed.tint == .careText)
        #expect(store.categoryName(created.category) == "Animals")
        #expect(store.categorySymbol(created.category) == "heart")
    }

    @Test("Reject blank, invalid symbol, duplicate custom and built-in names")
    func rejectsInvalidCategories() throws {
        let store = makeStore()
        #expect(throws: MoneyStore.CategoryProblem.invalidNameOrSymbol) {
            try store.addCategory(name: " \n ", symbol: "tag", tint: .ink)
        }
        #expect(throws: MoneyStore.CategoryProblem.invalidNameOrSymbol) {
            try store.addCategory(name: "Pets", symbol: "invalid.symbol", tint: .ink)
        }
        let first = try store.addCategory(name: "Pets", symbol: "pawprint", tint: .ink)
        #expect(throws: MoneyStore.CategoryProblem.duplicateName) {
            try store.addCategory(name: "  pEtS ", symbol: "tag", tint: .iron)
        }
        #expect(throws: MoneyStore.CategoryProblem.duplicateName) {
            try store.addCategory(name: "Food shop", symbol: "tag", tint: .iron)
        }
        #expect(throws: MoneyStore.CategoryProblem.duplicateName) {
            try store.updateCategory(id: first.id, name: "Shopping", symbol: "tag", tint: .iron)
        }
        #expect(store.customCategories.count == 1)
        #expect(store.customCategories[0].name == "Pets")
    }

    @Test("Deletion reassigns payments, recurring bills, limits and pending check items")
    func deleteReassignsAllFourReferences() throws {
        let store = makeStore()
        let removed = try store.addCategory(name: "Pets", symbol: "pawprint", tint: .ink)
        let replacement = try store.addCategory(name: "Household", symbol: "house", tint: .violetText)
        let card = Card(name: "Everyday", currencyCode: "GBP", tint: .violet, openingBalance: 10000)
        store.cards = [card]
        store.payments = [Payment(amount: Money(minorUnits: 500, currencyCode: "GBP"),
                                  category: removed.category, cardID: card.id, note: "Pet food")]
        // Use the normal creation pipeline so recurrence is materialized before deletion.
        let bill = Bill(name: "Monthly pet plan", amount: Money(minorUnits: 1000, currencyCode: "GBP"),
                        dueDate: store.now.addingTimeInterval(86400), repeats: .monthly,
                        systemImage: removed.systemImage, category: removed.category)
        let added = store.addBill(bill)
        try #require(added)
        store.plan.categoryLimits = [removed.category: 1200, replacement.category: 300]
        store.checkItems = [CheckItem(amount: Money(minorUnits: 200, currencyCode: "GBP"),
                                      merchant: "Vet", source: .file,
                                      suggestedCategory: removed.category, suggestedCardID: card.id,
                                      date: store.now)]
        let beforeBills = store.bills
        try #require(beforeBills.count > 1, "The recurring fixture must include a generated occurrence")
        #expect(beforeBills.contains { $0.id == bill.id })
        #expect(beforeBills.allSatisfy { $0.category == removed.category })
        let expectedBills = beforeBills.map { original -> Bill in
            var expected = original
            expected.category = replacement.category
            expected.systemImage = replacement.systemImage
            return expected
        }
        try store.deleteCategory(id: removed.id, replacement: replacement.category)
        #expect(store.categoryDetails(removed.category) == nil)
        #expect(store.payments.count == 1)
        #expect(store.payments[0].category == replacement.category)
        #expect(store.bills.count == beforeBills.count)
        #expect(store.bills.map(\.id) == beforeBills.map(\.id))
        // Full value equality protects amounts, due dates, series identity, anchors,
        // recurrence indices, payment status and every other non-category field.
        #expect(store.bills == expectedBills)
        #expect(store.bills.allSatisfy { $0.category == replacement.category })
        #expect(!store.bills.contains { $0.category == removed.category })
        #expect(store.plan.categoryLimits[removed.category] == nil)
        #expect(store.plan.categoryLimits[replacement.category] == 1500)
        #expect(store.checkItems.count == 1)
        #expect(store.checkItems[0].suggestedCategory == replacement.category)
    }

    @Test("Invalid replacement and overflow leave every reference unchanged")
    func failedDeletionIsAtomic() throws {
        let store = makeStore()
        let removed = try store.addCategory(name: "Pets", symbol: "pawprint", tint: .ink)
        let cardID = UUID()
        store.payments = [Payment(amount: Money(minorUnits: 100, currencyCode: "GBP"),
                                  category: removed.category, cardID: cardID)]
        store.plan.categoryLimits = [removed.category: 1, .other: Int.max]
        #expect(throws: MoneyStore.CategoryProblem.invalidReplacement) {
            try store.deleteCategory(id: removed.id, replacement: removed.category)
        }
        #expect(throws: MoneyStore.CategoryProblem.limitOverflow) {
            try store.deleteCategory(id: removed.id, replacement: .other)
        }
        #expect(store.customCategories.contains { $0.id == removed.id })
        #expect(store.payments[0].category == removed.category)
        #expect(store.plan.categoryLimits[removed.category] == 1)
        #expect(store.plan.categoryLimits[.other] == Int.max)
    }

    @Test("Current schema persists UUID-backed custom metadata and all category references")
    func currentSchemaRoundTrip() throws {
        let store = makeStore()
        let category = try store.addCategory(name: "Travel", symbol: "airplane", tint: .iron)
        let card = Card(name: "Everyday", currencyCode: "GBP", tint: .violet, openingBalance: 10000)
        store.cards = [card]
        store.payments = [Payment(amount: Money(minorUnits: 1234, currencyCode: "GBP"),
                                  category: category.category, cardID: card.id)]
        store.plan.categoryLimits = [category.category: 2500]
        let original = store.snapshot
        let encoded = try JSONEncoder().encode(original)
        let decoded = try JSONDecoder().decode(MoneySnapshot.self, from: encoded)
        #expect(decoded.version == MoneySnapshot.currentVersion)
        #expect(decoded.customCategories == original.customCategories)
        #expect(decoded.payments == original.payments)
        #expect(decoded.plan.categoryLimits == original.plan.categoryLimits)
        #expect(SpendCategory(rawValue: category.category.rawValue) == category.category)
    }

    @Test("Pre-v7 data decodes with built-in category and all existing payments preserved")
    func legacySnapshotCompatibility() throws {
        let store = makeStore()
        let card = Card(name: "Legacy", currencyCode: "GBP", tint: .violet, openingBalance: 10000)
        var legacy = store.snapshot
        legacy.version = 6
        legacy.cards = [card]
        legacy.payments = [Payment(amount: Money(minorUnits: 250, currencyCode: "GBP"),
                                   category: .groceries, cardID: card.id)]
        legacy.plan.categoryLimits = [.groceries: 900]
        let encoded = try JSONEncoder().encode(legacy)
        var object = try #require(JSONSerialization.jsonObject(with: encoded) as? [String: Any])
        object.removeValue(forKey: "customCategories")
        let oldBytes = try JSONSerialization.data(withJSONObject: object)
        let decoded = try JSONDecoder().decode(MoneySnapshot.self, from: oldBytes)
        #expect(decoded.version == 6)
        #expect(decoded.customCategories.isEmpty)
        #expect(decoded.cards == legacy.cards)
        #expect(decoded.payments == legacy.payments)
        #expect(decoded.plan.categoryLimits == legacy.plan.categoryLimits)
        #expect(SpendCategory.allCases.contains(.groceries))
    }

    @Test("Export and reimport retain a custom category, payment amount and note")
    func customCSVFlow() throws {
        let store = makeStore()
        let category = try store.addCategory(name: "Pet care", symbol: "pawprint", tint: .ink)
        let card = Card(name: "Everyday", currencyCode: "GBP", tint: .violet, openingBalance: 10000)
        let date = try #require(Calendar(identifier: .gregorian).date(from:
            DateComponents(year: 2026, month: 11, day: 5, hour: 9)))
        let payment = Payment(amount: Money(minorUnits: 1234, currencyCode: "GBP"),
                              category: category.category, cardID: card.id, note: "Vet visit", date: date)
        let csv = CSVExporter.csv(payments: [payment], cards: [card], customCategories: store.customCategories)
        let result = try CSVImporter.parse(csv, fractionDigits: 2, customCategories: store.customCategories)
        #expect(result.rows.count == 1)
        #expect(result.skippedLines == 0)
        #expect(result.rows[0].category == category.category)
        #expect(result.rows[0].minorUnits == 1234)
        #expect(result.rows[0].note == "Vet visit")
        #expect(result.rows[0].currencyCode == "GBP")
    }
}
