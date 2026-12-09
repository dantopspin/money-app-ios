import Foundation
import Testing
@testable import MoneyApp

struct UpcomingBillsCalendarTests {
    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        return calendar
    }

    private func date(_ year: Int, _ month: Int, _ day: Int) throws -> Date {
        try #require(calendar.date(from: DateComponents(year: year, month: month, day: day)))
    }

    private func bill(_ date: Date, name: String = "Rent") -> Bill {
        Bill(name: name, amount: Money(minorUnits: 1000, currencyCode: "GBP"), dueDate: date)
    }

    @Test func forecastsMonthEndWithoutChangingLedger() throws {
        let jan = try date(2028, 1, 31)
        let feb = try date(2028, 2, 29)
        let march = try date(2028, 3, 31)
        let bills = [bill(jan)]
        let next = try #require(UpcomingBillsCalendar.month(offset: 1, today: jan, calendar: calendar))
        let after = try #require(UpcomingBillsCalendar.month(offset: 2, today: jan, calendar: calendar))
        let febDays = UpcomingBillsCalendar.days(bills: bills, month: next, today: jan, calendar: calendar)
        let marchDays = UpcomingBillsCalendar.days(bills: bills, month: after, today: jan, calendar: calendar)
        #expect(febDays.map(\.date) == [feb])
        #expect(marchDays.map(\.date) == [march])
        #expect(febDays.first?.entries.first?.isProjected == true)
        #expect(bills.count == 1)
        let again = UpcomingBillsCalendar.days(bills: bills, month: next, today: jan, calendar: calendar)
        #expect(febDays.flatMap(\.entries).map(\.id) == again.flatMap(\.entries).map(\.id))
    }

    @Test func separatesOverduePaidAndFutureEntries() throws {
        let today = try date(2027, 1, 15)
        let old = bill(try date(2027, 1, 10), name: "Old")
        var paid = bill(try date(2027, 1, 20), name: "Paid")
        paid.paidOn = today
        let due = bill(today, name: "Due")
        let nextMonth = bill(try date(2027, 2, 1), name: "Next")
        let bills = [old, paid, due, nextMonth]
        let month = try #require(UpcomingBillsCalendar.month(offset: 0, today: today, calendar: calendar))
        let days = UpcomingBillsCalendar.days(bills: bills, month: month, today: today, calendar: calendar)
        #expect(days.flatMap(\.entries).map(\.bill.id) == [due.id])
        #expect(days.first?.entries.first?.isProjected == false)
        #expect(UpcomingBillsCalendar.overdue(bills: bills, today: today, calendar: calendar).flatMap(\.entries).map(\.bill.id) == [old.id])
    }

    @Test func closedSeriesDoesNotForecastAndMonthRangeIsBounded() throws {
        let today = try date(2027, 12, 31)
        var closed = bill(today)
        closed.seriesClosed = true
        let next = try #require(UpcomingBillsCalendar.month(offset: 1, today: today, calendar: calendar))
        #expect(next.start == (try date(2028, 1, 1)))
        #expect(UpcomingBillsCalendar.days(bills: [closed], month: next, today: today, calendar: calendar).isEmpty)
        #expect(UpcomingBillsCalendar.month(offset: 12, today: today, calendar: calendar) == nil)
        #expect(UpcomingBillsCalendar.month(offset: -1, today: today, calendar: calendar) == nil)
    }

    @Test func earlyPaidOccurrenceIsExcludedFromForecast() throws {
        let jan = try date(2027, 1, 31)
        let feb = try date(2027, 2, 28)
        let first = bill(jan)
        var paid = bill(feb)
        paid.seriesID = first.id
        paid.scheduleAnchor = jan
        paid.occurrenceIndex = 1
        paid.paidOn = jan
        let month = try #require(UpcomingBillsCalendar.month(offset: 1, today: jan, calendar: calendar))
        #expect(UpcomingBillsCalendar.days(bills: [first, paid], month: month, today: jan, calendar: calendar).isEmpty)
    }
}
