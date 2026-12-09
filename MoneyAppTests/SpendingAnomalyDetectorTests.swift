import Foundation
import Testing
@testable import MoneyApp

struct SpendingAnomalyDetectorTests {
    private var calendar: Calendar {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = .gmt
        return c
    }

    private var now: Date { Date(timeIntervalSince1970: 1_800_000_000) }
    private func gbp(_ units: Int) -> Money { Money(minorUnits: units, currencyCode: "GBP") }

    @Test func detectsUnusualExpenseOnlyWithSufficientBaselineAndExcludesTransfers() {
        let cardID = UUID()
        let plan = SpendingPlan(limit: gbp(100_000), start: now.addingTimeInterval(-5 * 86_400), end: now.addingTimeInterval(15 * 86_400), cycleOpeningCash: 100_000)
        let allowance = AllowanceCalculator.compute(plan: plan, payments: [], bills: [], now: now, calendar: calendar)

        // Insufficient history (only 3 prior expenses) -> no unusual expense alert
        var sparse: [Payment] = (1...3).map { i in
            Payment(amount: gbp(1_000), category: .eatingOut, cardID: cardID, note: "Lunch", date: now.addingTimeInterval(Double(-10 * i) * 86_400))
        }
        sparse.append(Payment(amount: gbp(6_000), category: .eatingOut, cardID: cardID, note: "Big dinner", date: now.addingTimeInterval(-86_400)))
        let sparseResult = SpendingAnomalyDetector.detect(payments: sparse, bills: [], plan: plan, allowance: allowance, now: now, calendar: calendar)
        #expect(!sparseResult.contains { $0.kind == .unusualExpense })

        // Sufficient history (6 prior expenses of £10) + recent £55 dinner -> flagged
        var rich: [Payment] = (1...6).map { i in
            Payment(amount: gbp(1_000), category: .eatingOut, cardID: cardID, note: "Lunch", date: now.addingTimeInterval(Double(-10 * i) * 86_400))
        }
        let bigDinner = Payment(amount: gbp(5_500), category: .eatingOut, cardID: cardID, note: "Big dinner", date: now.addingTimeInterval(-86_400))
        // Large transfer must be ignored completely
        let bigTransfer = Payment(kind: .move, amount: gbp(50_000), category: .other, cardID: cardID, date: now.addingTimeInterval(-86_400), destinationCardID: UUID(), destinationAmount: gbp(50_000))
        // Unresolved foreign payment must be ignored
        var unresolved = Payment(amount: Money(minorUnits: 50_000, currencyCode: "EUR"), category: .eatingOut, cardID: cardID, date: now.addingTimeInterval(-86_400))
        unresolved.planAmount = gbp(0)
        unresolved.planRate = nil

        rich.append(contentsOf: [bigDinner, bigTransfer, unresolved])
        let detected = SpendingAnomalyDetector.detect(payments: rich, bills: [], plan: plan, allowance: allowance, now: now, calendar: calendar)
        let unusual = detected.first { $0.kind == .unusualExpense }
        #expect(unusual?.paymentID == bigDinner.id)
        #expect(unusual?.category == .eatingOut)
    }

    @Test func detectsCategorySpikeAndSuppressesDuplicateDrift() {
        let cardID = UUID()
        let plan = SpendingPlan(limit: gbp(200_000), start: now.addingTimeInterval(-2 * 86_400), end: now.addingTimeInterval(28 * 86_400), cycleOpeningCash: 200_000)
        let allowance = AllowanceCalculator.compute(plan: plan, payments: [], bills: [], now: now, calendar: calendar)

        var payments: [Payment] = []
        // Window 1 (65–85 days ago): 3 x £10 = £30
        for d in [65, 72, 85] {
            payments.append(Payment(amount: gbp(1_000), category: .groceries, cardID: cardID, date: now.addingTimeInterval(Double(-d) * 86_400)))
        }
        // Window 2 (35–55 days ago): 3 x £15 = £45
        for d in [35, 45, 55] {
            payments.append(Payment(amount: gbp(1_500), category: .groceries, cardID: cardID, date: now.addingTimeInterval(Double(-d) * 86_400)))
        }
        // Window 3 (last 30 days): 3 x £30 = £90 (2x previous 30d -> spike)
        for d in [3, 10, 20] {
            payments.append(Payment(amount: gbp(3_000), category: .groceries, cardID: cardID, date: now.addingTimeInterval(Double(-d) * 86_400)))
        }

        let detected = SpendingAnomalyDetector.detect(payments: payments, bills: [], plan: plan, allowance: allowance, now: now, calendar: calendar)
        #expect(detected.contains { $0.kind == .categorySpike && $0.category == .groceries })
        // Drift is suppressed for the same category when spike is already reported
        #expect(!detected.contains { $0.kind == .categoryDrift && $0.category == .groceries })
    }

    @Test func detectsCategoryDriftWhenRisingGraduallyAcrossThreeWindows() {
        let cardID = UUID()
        let plan = SpendingPlan(limit: gbp(200_000), start: now.addingTimeInterval(-2 * 86_400), end: now.addingTimeInterval(28 * 86_400), cycleOpeningCash: 200_000)
        let allowance = AllowanceCalculator.compute(plan: plan, payments: [], bills: [], now: now, calendar: calendar)

        var payments: [Payment] = []
        // Window 1: £100, Window 2: £120, Window 3: £140 (+40% total, <1.5x of w2 so not a spike)
        payments.append(Payment(amount: gbp(10_000), category: .transport, cardID: cardID, date: now.addingTimeInterval(-95 * 86_400)))
        payments.append(Payment(amount: gbp(10_000), category: .transport, cardID: cardID, date: now.addingTimeInterval(-75 * 86_400)))
        payments.append(Payment(amount: gbp(12_000), category: .transport, cardID: cardID, date: now.addingTimeInterval(-45 * 86_400)))
        payments.append(Payment(amount: gbp(14_000), category: .transport, cardID: cardID, date: now.addingTimeInterval(-10 * 86_400)))

        let detected = SpendingAnomalyDetector.detect(payments: payments, bills: [], plan: plan, allowance: allowance, now: now, calendar: calendar)
        #expect(detected.contains { $0.kind == .categoryDrift && $0.category == .transport })
    }

    @Test func detectsUnsustainableSpendingPaceBeforePayday() {
        let cardID = UUID()
        let start = now.addingTimeInterval(-5 * 86_400)
        let end = now.addingTimeInterval(10 * 86_400)
        let plan = SpendingPlan(limit: gbp(60_000), start: start, end: end, cycleOpeningCash: 60_000)
        // Spent £360 in 5 days (£72/day) leaving £240 for 10 days (£24/day)
        let payments = (1...5).map { d in
            Payment(amount: gbp(7_200), category: .groceries, cardID: cardID, date: now.addingTimeInterval(Double(-d) * 86_400))
        }
        let allowance = AllowanceCalculator.compute(plan: plan, payments: payments, bills: [], now: now, calendar: calendar)
        let detected = SpendingAnomalyDetector.detect(payments: payments, bills: [], plan: plan, allowance: allowance, now: now, calendar: calendar)
        let pace = detected.first { $0.kind == .unsustainablePace }
        #expect(pace != nil)
        #expect((pace?.projectedShortfallDays ?? 0) >= 1)
    }
}
