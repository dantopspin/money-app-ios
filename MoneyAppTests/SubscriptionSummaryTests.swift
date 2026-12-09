import Foundation
import Testing
@testable import MoneyApp

@MainActor
struct SubscriptionSummaryTests {
    private let calendar = Calendar(identifier: .gregorian)

    @Test func recurrenceAndTotalsDoNotDuplicateBills() throws {
        let today = calendar.startOfDay(for: .now)
        let end = try #require(calendar.date(byAdding: .month, value: 12, to: today))
        let monthly = Bill(name: "Monthly", amount: Money(minorUnits: 1000, currencyCode: "GBP"), dueDate: today, isSubscription: true)
        let yearly = Bill(name: "Annual", amount: Money(minorUnits: 12000, currencyCode: "GBP"), dueDate: today, repeats: .yearly, isSubscription: true)
        let rent = Bill(name: "Rent", amount: Money(minorUnits: 50000, currencyCode: "GBP"), dueDate: today)
        let bills = CycleRoller.materialize([monthly, yearly, rent], before: end, calendar: calendar)
        let summary = SubscriptionSummary(bills: bills, today: today, currencyCode: "GBP", rates: nil)
        #expect(summary.active.count == 2)
        #expect(summary.monthly?.minorUnits == 2000)
        #expect(summary.annual?.minorUnits == 24000)
        #expect(bills.filter { $0.recurringID == monthly.id }.allSatisfy { $0.isSubscription == true })
        let decoded = try JSONDecoder().decode([Bill].self, from: JSONEncoder().encode(bills))
        #expect(decoded == bills)
    }

    @Test func cancellationAndScheduleEditingPreserveHistory() throws {
        let today = calendar.startOfDay(for: .now)
        let end = try #require(calendar.date(byAdding: .month, value: 2, to: today))
        var snapshot = MoneySnapshot.empty(currencyCode: "GBP", now: today, calendar: calendar)
        snapshot.plan.end = end
        let store = MoneyStore(snapshot: snapshot, now: today, calendar: calendar)
        let bill = Bill(name: "Streaming", amount: Money(minorUnits: 1000, currencyCode: "GBP"), dueDate: today, isSubscription: true)
        #expect(store.addBill(bill))
        let replacement = Bill(name: "Streaming", amount: Money(minorUnits: 2000, currencyCode: "GBP"), dueDate: today, isSubscription: true)
        #expect(store.replaceBillSeries(bill, with: replacement))
        #expect(SubscriptionSummary(bills: store.bills, today: today, currencyCode: "GBP", rates: nil).monthly?.minorUnits == 2000)
        #expect(store.stopBillSeries(replacement))
        #expect(SubscriptionSummary(bills: store.bills, today: today, currencyCode: "GBP", rates: nil).active.isEmpty)
    }

    @Test func intervalsAndMissingRates() {
        let today = Date.now
        let frequencies: [(Bill.Repeat, Int)] = [(.weekly, 52), (.everyTwoWeeks, 26), (.monthly, 12), (.everyThreeMonths, 4), (.yearly, 1)]
        for (interval, multiplier) in frequencies {
            let bill = Bill(name: "Test", amount: Money(minorUnits: 1200, currencyCode: "GBP"), dueDate: today, repeats: interval, isSubscription: true)
            let summary = SubscriptionSummary(bills: [bill], today: today, currencyCode: "GBP", rates: nil)
            #expect(summary.annual?.minorUnits == 1200 * multiplier)
            #expect(summary.monthly?.minorUnits == 100 * multiplier)
        }
        let foreign = Bill(name: "Foreign", amount: Money(minorUnits: 100, currencyCode: "USD"), dueDate: today, isSubscription: true)
        #expect(SubscriptionSummary(bills: [foreign], today: today, currencyCode: "GBP", rates: nil).monthly == nil)
    }

    @Test func hundredsOfOccurrencesStillCountOnce() throws {
        let today = calendar.startOfDay(for: .now)
        let end = try #require(calendar.date(byAdding: .year, value: 5, to: today))
        let bill = Bill(name: "Weekly", amount: Money(minorUnits: 1200, currencyCode: "GBP"), dueDate: today, repeats: .weekly, isSubscription: true)
        let bills = CycleRoller.materialize([bill], before: end, calendar: calendar)
        #expect(bills.count > 250)
        for _ in 0..<500 {
            let summary = SubscriptionSummary(bills: bills, today: today, currencyCode: "GBP", rates: nil)
            #expect(summary.active.count == 1)
            #expect(summary.annual?.minorUnits == 62400)
        }
    }
}

extension SubscriptionSummaryTests {
    @Test func monthEndAndLeapYearAnchors() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        for year in [2027, 2028] {
            let jan = try #require(calendar.date(from: DateComponents(year: year, month: 1, day: 31)))
            let end = try #require(calendar.date(from: DateComponents(year: year, month: 4, day: 1)))
            let bill = Bill(name: "Monthly", amount: Money(minorUnits: 1000, currencyCode: "GBP"), dueDate: jan, isSubscription: true)
            let occurrences = CycleRoller.materialize([bill], before: end, calendar: calendar)
            #expect(occurrences.prefix(3).map { calendar.component(.day, from: $0.dueDate) } == [31, year == 2028 ? 29 : 28, 31])
        }
    }

    @Test func earlyPaidBeyondHorizonIsNotRecreated() throws {
        let today = try #require(calendar.date(from: DateComponents(year: 2027, month: 1, day: 31)))
        let feb = try #require(calendar.date(from: DateComponents(year: 2027, month: 2, day: 28)))
        let march = try #require(calendar.date(from: DateComponents(year: 2027, month: 3, day: 31)))
        let original = Bill(name: "Monthly", amount: Money(minorUnits: 1000, currencyCode: "GBP"), dueDate: today, isSubscription: true)
        var paid = Bill(name: original.name, amount: original.amount, dueDate: feb, paidOn: today, isSubscription: true)
        paid.seriesID = original.id
        paid.scheduleAnchor = today
        paid.occurrenceIndex = 1
        var snapshot = MoneySnapshot.empty(currencyCode: "GBP", now: today, calendar: calendar)
        snapshot.plan.end = feb
        snapshot.bills = [original, paid]
        let store = MoneyStore(snapshot: snapshot, now: today, calendar: calendar)
        let replacement = Bill(name: original.name, amount: Money(minorUnits: 2000, currencyCode: "GBP"), dueDate: today, isSubscription: true)
        #expect(store.replaceBillSeries(original, with: replacement))
        #expect(store.bills.filter { calendar.isDate($0.dueDate, inSameDayAs: feb) }.count == 1)
        #expect(store.bills.contains { !$0.isPaid && $0.dueDate == march })
    }

    @Test func fxSummaryIsEstimateAndMissingRateIsNil() {
        let today = Date.now
        let bill = Bill(name: "Foreign", amount: Money(minorUnits: 1000, currencyCode: "USD"), dueDate: today, isSubscription: true)
        let rates = RateTable(base: "GBP", rates: ["USD": 2], updatedAt: today)
        let summary = SubscriptionSummary(bills: [bill], today: today, currencyCode: "GBP", rates: rates)
        #expect(summary.isEstimate)
        #expect(summary.monthly?.minorUnits == 500)
        #expect(SubscriptionSummary(bills: [bill], today: today, currencyCode: "GBP", rates: nil).annual == nil)
    }

    @Test func schemaElevenAndLegacySubscriptionMarkers() throws {
        let today = Date.now
        var snapshot = MoneySnapshot.empty(currencyCode: "GBP", now: today, calendar: calendar)
        snapshot.bills = [Bill(name: "Subscription", amount: Money(minorUnits: 1000, currencyCode: "GBP"), dueDate: today, isSubscription: true)]
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        let data = try encoder.encode(snapshot)
        let decoded = try JSONDecoder().decode(MoneySnapshot.self, from: data)
        #expect(decoded.version == MoneySnapshot.currentVersion)
        #expect(try encoder.encode(decoded) == data)
        var json = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
        for version in [0, 7, 8, 9, 10, 11] {
            if version == 0 { json.removeValue(forKey: "version") } else { json["version"] = version }
            for marker in [true, false] {
                var bills = try #require(json["bills"] as? [[String: Any]])
                if marker { bills[0]["isSubscription"] = true } else { bills[0].removeValue(forKey: "isSubscription") }
                json["bills"] = bills
                let legacy = try JSONDecoder().decode(MoneySnapshot.self, from: JSONSerialization.data(withJSONObject: json))
                #expect(legacy.version == version)
                #expect(legacy.bills.first?.isSubscription == (marker ? true : nil))
                #expect(legacy.bills.first?.id == snapshot.bills.first?.id)
            }
        }
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        try data.write(to: folder.appending(path: "money-backup.json"))
        try Data("bad".utf8).write(to: folder.appending(path: "money.json"))
        guard case .loaded(let recovered) = MoneySnapshot.load(from: folder) else {
            Issue.record("Backup did not recover")
            return
        }
        #expect(recovered.bills == snapshot.bills)
        let futureVersion = MoneySnapshot.currentVersion + 1
        json["version"] = futureVersion
        let newer = try JSONSerialization.data(withJSONObject: json)
        try newer.write(to: folder.appending(path: "money.json"))
        guard case .tooNew(let version) = MoneySnapshot.load(from: folder) else {
            Issue.record("Newer file was not refused")
            return
        }
        #expect(version == futureVersion)
        #expect(try Data(contentsOf: folder.appending(path: "money.json")) == newer)
    }
}
