import Foundation
import Testing
@testable import MoneyApp

/// Payments of one time keep the order they were added in, everywhere they're listed.
@MainActor
struct PaymentOrderTests {
    let now = Date(timeIntervalSince1970: 1_800_000_000)

    /// Five payments at one time, added A to E, with an older and a later one around them.
    func makeStore() -> MoneyStore {
        let store = MoneyStore.sample(now: now)
        let card = store.cards[0]
        func payment(_ note: String, at date: Date) -> Payment {
            Payment(amount: Money(minorUnits: 100, currencyCode: card.currencyCode), category: .groceries, cardID: card.id, note: note, date: date)
        }
        store.payments = [payment("later", at: now.addingTimeInterval(1))]
            + ["A", "B", "C", "D", "E"].map { payment($0, at: now) }
            + [payment("older", at: now.addingTimeInterval(-1))]
        return store
    }

    let newest = ["later", "E", "D", "C", "B", "A", "older"]

    @Test("The last added comes first, on Today and in History")
    func listsAgree() {
        let store = makeStore()
        #expect(store.todaysPayments(for: .all).map(\.note) == newest)
        #expect(store.daySections(matching: "", filter: .all).flatMap(\.payments).map(\.note) == newest)
        #expect(store.payments.newest?.note == "later")
    }

    @Test("Export is the exact reverse")
    func exportOrder() {
        let store = makeStore()
        #expect(store.payments.oldestFirst().map(\.note) == newest.reversed())
        let lines = CSVExporter.csv(payments: store.payments, cards: store.cards).split(whereSeparator: \.isNewline).dropFirst()
        #expect(lines.map { $0.split(separator: ",", omittingEmptySubsequences: false)[6] } == newest.reversed().map { Substring($0) })
    }

    @Test("Saving, editing and reopening don't reorder them")
    func survivesChanges() throws {
        let store = makeStore()
        var edited = try #require(store.payments.first { $0.note == "B" })
        edited.category = .transport
        #expect(store.save(edited))
        let saved = try JSONDecoder().decode(MoneySnapshot.self, from: JSONEncoder().encode(store.snapshot))
        #expect(saved.payments.newestFirst().map(\.note) == newest)
    }

    @Test("Undoing a delete puts it back where it was", arguments: ["A", "C", "E", "older"])
    func undoKeepsPlace(note: String) throws {
        let store = makeStore()
        store.delete(try #require(store.payments.first { $0.note == note }))
        #expect(!store.payments.contains { $0.note == note })
        store.undoLastChange()
        #expect(store.payments.newestFirst().map(\.note) == newest)
    }

    @Test("Two added through Add in one sitting: the second is on top")
    func oneSitting() throws {
        let store = makeStore()
        for note in ["first", "second"] {
            let model = AddPaymentModel(editing: nil, currencyCode: "GBP")
            model.start(in: store)
            model.press(.digit(5))
            model.note = note
            #expect(store.save(try #require(model.makePayment(currencyCode: model.currencyCode(in: store)))))
        }
        #expect(store.todaysPayments(for: .all).prefix(3).map(\.note) == ["later", "second", "first"])
    }

    @Test("A suggestion comes from the last added of one time")
    func suggestion() {
        let amount = Money(minorUnits: 100, currencyCode: "GBP")
        let card = UUID()
        let model = AddPaymentModel(editing: nil, currencyCode: "GBP")
        model.note = "Market"
        model.suggestCategory(from: [SpendCategory.groceries, .shopping, .transport].map {
            Payment(amount: amount, category: $0, cardID: card, note: "Market", date: now)
        })
        #expect(model.suggestedCategory == .transport)
    }
}

struct AmountTextTests {
    @Test("Text after an amount adds no digits to it", arguments: [
        ("12.5 ref A-1", 1_250), ("12 ref A-1", 1_200), ("1250 ref A-1", 125_000), ("12.50 ref 99", 1_250),
        ("12.50 123", 1_250), ("1250 123", 125_000), ("12,50 EUR 7", 1_250), ("£12.50, card 4242", 1_250),
        ("12.50 (2 items)", 1_250), ("12.50x2", 1_250), ("1 234,56 ref 7", 123_456), ("1,234.56 no.8", 123_456),
    ])
    func trailing(text: String, expected: Int) {
        #expect(CSVImporter.parseAmount(text, fractionDigits: 2) == expected)
    }

    @Test("Every way of writing one number still reads whole", arguments: [
        ("1 234 567,89", 123_456_789), ("1\u{00A0}234,56", 123_456), ("1\u{202F}234,56 €", 123_456), ("350 000,00", 35_000_000),
        ("12 345", 1_234_500), ("1'234.50", 123_450), ("1’234’567.50", 123_456_750), ("12,34,567.00", 123_456_700),
        (".50", 50), ("-.50", -50), ("12.", 1_200), ("Rs.500", 50_000), ("Rs. 500", 50_000), ("$ 12.50", 1_250),
        ("-12.50", -1_250), ("£-12.50", -1_250), ("-£12.50", -1_250), ("12.50-", -1_250), ("(12.50)", -1_250), ("−1 234,50", -123_450),
    ])
    func whole(text: String, expected: Int) {
        #expect(CSVImporter.parseAmount(text, fractionDigits: 2) == expected)
    }

    @Test("No number is no amount", arguments: ["", "ref", "-", "£", ".,"])
    func none(text: String) {
        #expect(CSVImporter.parseAmount(text, fractionDigits: 2) == nil)
    }
}
