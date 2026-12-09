import Foundation
import Testing
@testable import MoneyApp

@MainActor
struct CategoryLimitAlertTests {
    @Test(arguments: [(79, 100, 0, nil), (80, 100, 0, 80), (99, 100, 80, nil), (100, 100, 80, 100), (100, 100, 0, 100), (120, 100, 100, nil)] as [(Int, Int, Int, Int?)])
    func threshold(spent: Int, limit: Int, previous: Int, expected: Int?) {
        #expect(Reminders.limitAlertThreshold(spent: spent, limit: limit, previous: previous) == expected)
    }

    @Test func exactMinorUnitBoundaryAndOverflow() {
        #expect(Reminders.limitAlertThreshold(spent: 3, limit: 4, previous: 0) == nil)
        #expect(Reminders.limitAlertThreshold(spent: 4, limit: 4, previous: 0) == 100)
        #expect(Reminders.limitAlertThreshold(spent: Int.max - Int.max / 5, limit: Int.max, previous: 0) == 80)
        #expect(Reminders.limitAlertThreshold(spent: 10, limit: 0, previous: 0) == nil)
        #expect(Reminders.limitAlertThreshold(spent: -1, limit: 100, previous: 0) == nil)
    }

    @Test func financialCleanupIncludesLimitNotifications() {
        #expect(Reminders.isFinancial("category-limit.123.groceries:80"))
        #expect(!Reminders.isFinancial("trial"))
    }
}
