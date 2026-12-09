import Foundation
import Testing
@testable import MoneyApp

struct RecurringSuggestionsTests {
    @Test func exactWeeklyPatternDoesNotDuplicateExistingBill() throws {
        let calendar = Calendar(identifier: .gregorian)
        let today = calendar.startOfDay(for: Date(timeIntervalSince1970: 1_800_000_000))
        let card = UUID()
        let amount = Money(minorUnits: 500, currencyCode: "GBP")
        let payments = [-15, -8, -1].compactMap { offset -> Payment? in
            guard let date = calendar.date(byAdding: .day, value: offset, to: today) else { return nil }
            return Payment(amount: amount, category: .groceries, cardID: card, note: "Coffee", date: date)
        }
        let suggestions = RecurringSuggestions.candidates(payments: payments, bills: [], today: today, calendar: calendar)
        #expect(suggestions.count == 1)
        #expect(suggestions.first?.repeats == .weekly)
        let due = try #require(suggestions.first?.nextDue)
        let bill = Bill(name: "Coffee", amount: amount, dueDate: due, repeats: .weekly)
        #expect(RecurringSuggestions.candidates(payments: payments, bills: [bill], today: today, calendar: calendar).isEmpty)
    }
}
