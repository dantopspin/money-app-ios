import Foundation
import SwiftUI
import Testing
import UIKit
@testable import MoneyApp

/// The redesigned Today: the stack's rule for "To spend", Log again's ranking and
/// one-tap logging, the bills grid's list, and the Today card's words.
@MainActor
struct TodayRedesignTests {
    let calendar = Calendar(identifier: .gregorian)
    let now = Date(timeIntervalSince1970: 1_796_500_000)

    func money(_ minorUnits: Int, _ code: String = "GBP") -> Money {
        Money(minorUnits: minorUnits, currencyCode: code)
    }

    func store(cards: [Card], payments: [Payment] = [], bills: [Bill] = []) -> MoneyStore {
        let start = calendar.startOfDay(for: now)
        let snapshot = MoneySnapshot(
            cards: cards,
            payments: payments,
            bills: bills,
            plan: SpendingPlan(
                limit: money(200_000),
                start: calendar.date(byAdding: .day, value: -3, to: start) ?? start,
                end: calendar.date(byAdding: .day, value: 27, to: start) ?? start
            ),
            checkItems: []
        )
        return MoneyStore(snapshot: snapshot, now: now, calendar: calendar)
    }

    func spend(_ note: String, _ amount: Int, card: Card, daysAgo: Double, category: SpendCategory = .eatingOut, code: String = "GBP") -> Payment {
        Payment(amount: money(amount, code), category: category, cardID: card.id, note: note, date: now.addingTimeInterval(-daysAgo * 86_400))
    }

    // MARK: Stack rule

    @Test("\"To spend\" joins the stack only from the second card you live on", arguments: [0, 1, 2, 3])
    func aggregateNeedsTwoSpendableCards(spendable: Int) {
        let cards = (0..<spendable).map { Card(name: "Card \($0)", currencyCode: "GBP", tint: .ink, openingBalance: 10_000) }
        let summaries = store(cards: cards).todayStackSummaries
        #expect(summaries.contains { $0.id == .all } == (spendable >= 2))
        #expect(summaries.filter { $0.id != .all }.count == spendable)
        if spendable >= 2 { #expect(summaries.first?.id == .all, "The aggregate sits at the back of the pile") }
    }

    @Test("A tracked card doesn't bring \"To spend\" back")
    func trackedCardDoesNotCount() {
        let everyday = Card(name: "Everyday", currencyCode: "GBP", tint: .berry, openingBalance: 100_000)
        let savings = Card(name: "Savings", currencyCode: "GBP", tint: .mint, openingBalance: 500_000, isSpendable: false)
        let summaries = store(cards: [everyday, savings]).todayStackSummaries
        #expect(!summaries.contains { $0.id == .all })
        #expect(summaries.map(\.name) == ["Everyday", "Savings"])
    }

    // MARK: Log again ranking

    @Test("Most frequent first, a tie to the most recent, three at most")
    func rankingOrder() {
        let card = Card(name: "Everyday", currencyCode: "GBP", tint: .berry, openingBalance: 100_000)
        let payments = [
            spend("Coffee", 450, card: card, daysAgo: 1),
            spend("coffee ", 450, card: card, daysAgo: 2),
            spend("Coffee", 450, card: card, daysAgo: 3),
            spend("Lunch", 1_200, card: card, daysAgo: 4),
            spend("Lunch", 1_200, card: card, daysAgo: 5),
            spend("Taxi", 1_800, card: card, daysAgo: 1, category: .transport),
            spend("Taxi", 1_800, card: card, daysAgo: 6, category: .transport),
            spend("Cinema", 1_500, card: card, daysAgo: 2, category: .fun),
        ]
        let items = QuickLogRanking.items(from: payments, currencyCode: "GBP", now: now, calendar: calendar)
        #expect(items.map(\.template.note) == ["Coffee", "Taxi", "Lunch"])
        #expect(items.map(\.count) == [3, 2, 2])
        #expect(items.first?.template.date == payments[0].date, "The template is the latest of its kind")
    }

    @Test("Same note at another amount is another habit")
    func amountSplitsHabits() {
        let card = Card(name: "Everyday", currencyCode: "GBP", tint: .berry, openingBalance: 100_000)
        let payments = [spend("Coffee", 450, card: card, daysAgo: 1), spend("Coffee", 520, card: card, daysAgo: 2)]
        #expect(QuickLogRanking.items(from: payments, currencyCode: "GBP", now: now, calendar: calendar).count == 2)
    }

    @Test("Only your own spending from the last 30 days, in the card's currency")
    func rankingExclusions() {
        let card = Card(name: "Everyday", currencyCode: "GBP", tint: .berry, openingBalance: 100_000)
        var shared = spend("Shared", 300, card: card, daysAgo: 1)
        shared.addedBy = "Sam"
        var income = spend("Pay", 100_000, card: card, daysAgo: 1)
        income.kind = .moneyIn
        var billPayment = spend("Rent", 55_000, card: card, daysAgo: 1)
        billPayment.billID = UUID()
        let payments = [
            spend("Old", 300, card: card, daysAgo: 31),
            spend("Future", 300, card: card, daysAgo: -1),
            spend("Euros", 300, card: card, daysAgo: 1, code: "EUR"),
            shared, income, billPayment,
            spend("Kept", 300, card: card, daysAgo: 29),
        ]
        let items = QuickLogRanking.items(from: payments, currencyCode: "GBP", now: now, calendar: calendar)
        #expect(items.map(\.template.note) == ["Kept"])
    }

    // MARK: One-tap logging

    @Test("A tap logs a copy now, to the chosen card, and Undo takes it back")
    func quickLogAndUndo() throws {
        let everyday = Card(name: "Everyday", currencyCode: "GBP", tint: .berry, openingBalance: 100_000)
        let cash = Card(name: "Cash", currencyCode: "GBP", tint: .mint, openingBalance: 5_000)
        let coffee = spend("Coffee", 450, card: everyday, daysAgo: 2)
        let store = store(cards: [everyday, cash], payments: [coffee])

        #expect(store.quickLog(coffee, to: cash.id))
        let logged = try #require(store.payments.last)
        #expect(logged.id != coffee.id)
        #expect(logged.cardID == cash.id && logged.amount == coffee.amount && logged.note == "Coffee")
        #expect(logged.date == store.now)
        #expect(store.lastChange == .quickLogged(logged))

        store.undoLastChange()
        #expect(store.payments.map(\.id) == [coffee.id])
        #expect(store.lastChange == nil)
    }

    @Test("Never to a tracked card, or one in another currency")
    func quickLogRefusesWrongCards() {
        let everyday = Card(name: "Everyday", currencyCode: "GBP", tint: .berry, openingBalance: 100_000)
        let savings = Card(name: "Savings", currencyCode: "GBP", tint: .mint, openingBalance: 5_000, isSpendable: false)
        let euros = Card(name: "Euros", currencyCode: "EUR", tint: .ocean, openingBalance: 5_000)
        let coffee = spend("Coffee", 450, card: everyday, daysAgo: 2)
        let store = store(cards: [everyday, savings, euros], payments: [coffee])

        #expect(!store.quickLog(coffee, to: savings.id))
        #expect(!store.quickLog(coffee, to: euros.id))
        #expect(store.payments.count == 1)
        #expect(store.quickLogAlternatives(for: QuickLogItem(template: coffee, count: 1), excluding: everyday.id).isEmpty)
    }

    @Test("The saved card choice is kept only while it's a card you live on")
    func targetFallsBack() {
        let everyday = Card(name: "Everyday", currencyCode: "GBP", tint: .berry, openingBalance: 100_000)
        let cash = Card(name: "Cash", currencyCode: "GBP", tint: .mint, openingBalance: 5_000)
        let savings = Card(name: "Savings", currencyCode: "GBP", tint: .ocean, openingBalance: 5_000, isSpendable: false)
        let store = store(cards: [everyday, cash, savings])
        #expect(store.quickLogTarget(storedID: cash.id.uuidString)?.id == cash.id)
        #expect(store.quickLogTarget(storedID: savings.id.uuidString)?.id == everyday.id)
        #expect(store.quickLogTarget(storedID: "")?.id == everyday.id)
        #expect(self.store(cards: [savings]).quickLogTarget(storedID: "") == nil)
    }

    @Test("Quick-log Undo is offered for 4 s, other saves keep 5 s")
    func undoWindows() {
        #expect(Metrics.quickLogUndoWindow == .seconds(4))
        #expect(Metrics.undoWindow == .seconds(5))
    }

    // MARK: Bills grid

    @Test("Due before payday: unpaid bills in this cycle, soonest first, four at most")
    func billsBeforePayday() {
        let day: (Int) -> Date = { self.calendar.date(byAdding: .day, value: $0, to: self.now) ?? self.now }
        let bills = [
            Bill(name: "Utilities", amount: money(120_000), dueDate: day(5)),
            Bill(name: "Rent", amount: money(200_000), dueDate: day(1)),
            Bill(name: "Paid", amount: money(1_000), dueDate: day(2), paidOn: now),
            Bill(name: "After payday", amount: money(1_000), dueDate: day(40)),
            Bill(name: "Phone", amount: money(2_400), dueDate: day(8)),
            Bill(name: "Gym", amount: money(2_600), dueDate: day(9)),
            Bill(name: "Fifth", amount: money(900), dueDate: day(10)),
        ]
        let card = Card(name: "Everyday", currencyCode: "GBP", tint: .berry, openingBalance: 100_000)
        let names = store(cards: [card], bills: bills).billsDueBeforePayday.map(\.name)
        #expect(names == ["Rent", "Utilities", "Phone", "Gym"])
    }

    // MARK: Today card

    @Test("Words on the Today card clear 4.5:1, and 7:1 with Increase Contrast")
    func todayCardContrast() {
        for trait in ContrastTests.traits {
            let increased = trait.name.contains("contrast")
            let floor = increased ? 7.0 : 4.5
            let white = ContrastTests.ratio(Palette.onTodayCard, on: Palette.todayCard, in: trait.value)
            #expect(white >= floor, "White on the Today card, \(trait.name): \(ContrastTests.rounded(white))")
            // Increase Contrast swaps the secondary words to full white, checked above.
            guard !increased else { continue }
            let secondary = Self.ratio(white: 0.85, on: Palette.todayCard, in: trait.value)
            #expect(secondary >= 4.5, "Secondary words on the Today card, \(trait.name): \(ContrastTests.rounded(secondary))")
        }
    }

    /// White at `alpha` composited on `background`, against that background.
    static func ratio(white alpha: Double, on background: Color, in traits: UITraitCollection) -> Double {
        var red: CGFloat = 0, green: CGFloat = 0, blue: CGFloat = 0, opacity: CGFloat = 0
        UIColor(background).resolvedColor(with: traits).getRed(&red, green: &green, blue: &blue, alpha: &opacity)
        func linear(_ c: Double) -> Double { c <= 0.04045 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4) }
        func luminance(_ r: Double, _ g: Double, _ b: Double) -> Double {
            0.2126 * linear(r) + 0.7152 * linear(g) + 0.0722 * linear(b)
        }
        let mix = { (c: CGFloat) in alpha + (1 - alpha) * Double(c) }
        let front = luminance(mix(red), mix(green), mix(blue))
        let back = luminance(Double(red), Double(green), Double(blue))
        return (max(front, back) + 0.05) / (min(front, back) + 0.05)
    }

    // MARK: Audit fixes

    @Test("A pill keeps its identity after it's logged, and its place while Today is up")
    func pillsHoldStill() {
        let card = Card(name: "Everyday", currencyCode: "GBP", tint: .berry, openingBalance: 100_000)
        let coffee = spend("Coffee", 450, card: card, daysAgo: 1)
        let lunch = spend("Lunch", 1_200, card: card, daysAgo: 2)
        let before = QuickLogRanking.items(from: [coffee, coffee, lunch].enumerated().map { i, p in
            Payment(amount: p.amount, category: p.category, cardID: p.cardID, note: p.note, date: p.date.addingTimeInterval(Double(-i)))
        }, currencyCode: "GBP", now: now, calendar: calendar)
        let pinned = before.map(\.id)
        // Lunch logged three more times now outranks Coffee…
        let after = QuickLogRanking.items(from: [coffee, coffee, lunch, lunch, lunch, lunch], currencyCode: "GBP", now: now, calendar: calendar)
        #expect(after.first?.template.note == "Lunch")
        // …but on screen the order holds, and identities match across the log.
        #expect(QuickLogSection.ordered(after, by: pinned).map(\.id) == pinned)
        #expect(Set(after.map(\.id)) == Set(pinned))
    }

    @Test("A bill paid on Today keeps its place until Today next appears")
    func paidBillsHoldTheirPlace() {
        let day: (Int) -> Date = { self.calendar.date(byAdding: .day, value: $0, to: self.now) ?? self.now }
        var rent = Bill(name: "Rent", amount: money(200_000), dueDate: day(1))
        let utilities = Bill(name: "Utilities", amount: money(120_000), dueDate: day(5))
        let pinned = [rent.id, utilities.id]
        rent.paidOn = now
        let shown = BillsDueSection.shown(pinned: pinned, due: [utilities], all: [rent, utilities])
        #expect(shown.map(\.name) == ["Rent", "Utilities"])
        #expect(shown.first?.isPaid == true)
        let phone = Bill(name: "Phone", amount: money(2_400), dueDate: day(8))
        #expect(BillsDueSection.shown(pinned: pinned, due: [utilities, phone], all: [rent, utilities, phone]).map(\.name) == ["Rent", "Utilities", "Phone"])
    }

    @Test("Names and notes stop at their limits without splitting a character")
    func textLimits() {
        let long = String(repeating: "Ä", count: 50) + "👩‍👩‍👧"
        #expect(TextLimit.clamped(long, to: TextLimit.name).count == TextLimit.name)
        #expect(TextLimit.clamped("Rent", to: TextLimit.name) == "Rent")
        let emoji = String(repeating: "👩‍👩‍👧", count: 130)
        #expect(TextLimit.clamped(emoji, to: TextLimit.note) == String(repeating: "👩‍👩‍👧", count: TextLimit.note))
    }

    @Test("Bill completion holds slot briefly, dismisses cleanly, collapses on final bill, and restores on undo")
    func billCompletionPresentationLifecycle() throws {
        let day: (Int) -> Date = { self.calendar.date(byAdding: .day, value: $0, to: self.now) ?? self.now }
        let rent = Bill(name: "Rent", amount: money(100_000), dueDate: day(1), repeats: .monthly, systemImage: "house")
        let internet = Bill(name: "Internet", amount: money(4_000), dueDate: day(3), repeats: .monthly, systemImage: "wifi")
        let nextCycleRent = Bill(name: "Rent", amount: money(100_000), dueDate: day(31), repeats: .monthly, systemImage: "house")
        let card = Card(name: "Main", currencyCode: "GBP", tint: .violet, openingBalance: 500_000, isSpendable: true)
        let plan = SpendingPlan(limit: money(500_000), start: now, end: day(14), cycleOpeningCash: 500_000)
        let store = MoneyStore(
            snapshot: MoneySnapshot(cards: [card], payments: [], bills: [rent, internet, nextCycleRent], plan: plan, checkItems: []),
            now: now,
            calendar: calendar
        )

        var presentation = BillsDuePresentationState()

        // 1. Multiple outstanding bills: pay Rent -> immediate commit + brief in-slot hold + repeated tap ignored
        let visibleBefore = presentation.displayed(due: store.billsDueBeforePayday, all: store.bills, planEnd: store.plan.end)
        #expect(visibleBefore.map(\.id) == [rent.id, internet.id])

        #expect(store.markPaid(rent))
        #expect(store.payments.count == 1)
        let startedFirst = presentation.beginCompletion(rent.id, visibleOrder: visibleBefore.map(\.id))
        #expect(startedFirst)
        // Repeated tap while completing does not re-enter or duplicate payment
        let startedDuplicate = presentation.beginCompletion(rent.id, visibleOrder: visibleBefore.map(\.id))
        #expect(!startedDuplicate)
        #expect(!store.markPaid(rent))
        #expect(store.payments.count == 1)

        // During acknowledgement beat, Rent stays in slot 0 as paid so Internet doesn't jump under finger
        let duringAck = presentation.displayed(due: store.billsDueBeforePayday, all: store.bills, planEnd: store.plan.end)
        #expect(duringAck.map(\.id) == [rent.id, internet.id])
        #expect(duringAck.first?.isPaid == true)

        // After acknowledgement beat, Rent dismisses and Internet remains; recurring next-cycle Rent stays untouched
        presentation.finishCompletion(rent.id)
        let afterFirst = presentation.displayed(due: store.billsDueBeforePayday, all: store.bills, planEnd: store.plan.end)
        #expect(afterFirst.map(\.id) == [internet.id])
        #expect(store.bills.first { $0.id == nextCycleRent.id }?.isPaid == false)

        // 2. Undo / deleting Rent's payment restores Rent to slot 0 in due-date order
        let rentPayment = try #require(store.payments.first { $0.billID == rent.id })
        store.delete(rentPayment)
        presentation.reconcile(unpaidDueIDs: Set(store.billsDueBeforePayday.map(\.id)))
        let afterUndo = presentation.displayed(due: store.billsDueBeforePayday, all: store.bills, planEnd: store.plan.end)
        #expect(afterUndo.map(\.id) == [rent.id, internet.id])

        // 3. Pay both remaining bills -> final card dismissal collapses the section (empty displayed list)
        #expect(store.markPaid(rent))
        let startedRentAgain = presentation.beginCompletion(rent.id, visibleOrder: afterUndo.map(\.id))
        #expect(startedRentAgain)
        presentation.finishCompletion(rent.id)

        let remainingOrder = presentation.displayed(due: store.billsDueBeforePayday, all: store.bills, planEnd: store.plan.end).map(\.id)
        #expect(remainingOrder == [internet.id])
        #expect(store.markPaid(internet))
        let startedInternet = presentation.beginCompletion(internet.id, visibleOrder: remainingOrder)
        #expect(startedInternet)
        // Still visible during brief acknowledgement
        #expect(presentation.displayed(due: store.billsDueBeforePayday, all: store.bills, planEnd: store.plan.end).map(\.id) == [internet.id])
        // Collapses completely once dismissal completes
        presentation.finishCompletion(internet.id)
        #expect(presentation.displayed(due: store.billsDueBeforePayday, all: store.bills, planEnd: store.plan.end).isEmpty)
    }

    @Test("Failed bill payment never enters completing state or dismisses the bill")
    func failedBillPaymentNeverDismisses() {
        let day: (Int) -> Date = { self.calendar.date(byAdding: .day, value: $0, to: self.now) ?? self.now }
        let eurBill = Bill(name: "Hotel", amount: Money(minorUnits: 5_000, currencyCode: "EUR"), dueDate: day(2))
        let gbpCard = Card(name: "Main", currencyCode: "GBP", tint: .violet, openingBalance: 100_000, isSpendable: true)
        let plan = SpendingPlan(limit: money(100_000), start: now, end: day(14), cycleOpeningCash: 100_000)
        let store = MoneyStore(
            snapshot: MoneySnapshot(cards: [gbpCard], payments: [], bills: [eurBill], plan: plan, checkItems: []),
            now: now,
            calendar: calendar
        )

        let presentation = BillsDuePresentationState()
        // No EUR card -> markPaid fails
        #expect(!store.markPaid(eurBill))
        #expect(store.payments.isEmpty)
        #expect(!presentation.isCompleting(eurBill.id))
        #expect(presentation.displayed(due: store.billsDueBeforePayday, all: store.bills, planEnd: store.plan.end).map(\.id) == [eurBill.id])
    }

    @Test("D11: Shared-plan deletion permission parity holds across UI helper and authoritative delete boundary")
    func sharedPlanDeletionPermissionParity() {
        let day: (Int) -> Date = { self.calendar.date(byAdding: .day, value: $0, to: self.now) ?? self.now }
        let card = Card(name: "Main", currencyCode: "GBP", tint: .violet, openingBalance: 100_000, isSpendable: true)
        let ownPayment = Payment(amount: money(1_200), category: .groceries, cardID: card.id, note: "Milk", date: now)
        var partnerPayment = Payment(amount: money(3_400), category: .groceries, cardID: card.id, note: "Dinner", date: now)
        partnerPayment.addedBy = "Partner"
        let plan = SpendingPlan(limit: money(100_000), start: now, end: day(14), cycleOpeningCash: 100_000)
        let store = MoneyStore(
            snapshot: MoneySnapshot(cards: [card], payments: [ownPayment, partnerPayment], bills: [], plan: plan, checkItems: []),
            now: now,
            calendar: calendar
        )

        #expect(store.canDeletePayment(ownPayment))
        #expect(!store.canDeletePayment(partnerPayment))

        // Authoritative mutation boundary refuses partner payment deletion
        store.delete(partnerPayment)
        #expect(store.payments.contains { $0.id == partnerPayment.id })
        #expect(store.lastChange == nil)

        // Own payment deletes cleanly and offers Undo
        store.delete(ownPayment)
        #expect(!store.payments.contains { $0.id == ownPayment.id })
        #expect(store.lastChange != nil)
    }
}

