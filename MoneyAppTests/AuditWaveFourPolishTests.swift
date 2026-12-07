import Foundation
import SwiftUI
import Testing
import UIKit
@testable import MoneyApp

@MainActor
struct AuditWaveFourPolishTests {
    @Test("H17: Card.Tint.secondaryForeground(increasedContrast:) clears 4.5:1 on every tint in all modes")
    func cardTintSecondaryForegroundClearsContrast() {
        for trait in ContrastTests.traits {
            let highContrast = trait.value.accessibilityContrast == .high
            for tint in Card.Tint.allCases {
                let fg = tint.secondaryForeground(increasedContrast: highContrast)
                let ratio = ContrastTests.ratio(fg, on: tint.background, in: trait.value)
                #expect(ratio >= 4.5, "\(tint) secondaryForeground in \(trait.name) was \(ratio)")
            }
        }
    }

    @Test("H17: FeatureIntroSheet hero badge (onTodayCard on todayCard) clears 4.5:1 in all modes")
    func featureIntroHeroBadgeClearsContrast() {
        for trait in ContrastTests.traits {
            let ratio = ContrastTests.ratio(Palette.onTodayCard, on: Palette.todayCard, in: trait.value)
            #expect(ratio >= 4.5, "onTodayCard on todayCard in \(trait.name) was \(ratio)")
        }
    }

    @Test("Tier 3: AppIcons flips directional drawn icons for RTL")
    func appIconsFlipsDirectionalSymbolsForRTL() {
        #expect(AppIcons.flipsForRTL("chevron.right"))
        #expect(AppIcons.flipsForRTL("bubble.left"))
        #expect(AppIcons.flipsForRTL("wave.3.right"))
        #expect(!AppIcons.flipsForRTL("bell"))
        #expect(!AppIcons.flipsForRTL("lock"))
    }

    @Test("Tier 3: PaydayForecast subtracts plan.setAside from projectedLeft")
    func paydayForecastRespectsSetAside() {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(secondsFromGMT: 0)!
        let start = cal.date(from: DateComponents(year: 2026, month: 11, day: 1))!
        let now = cal.date(from: DateComponents(year: 2026, month: 11, day: 5, hour: 12))!
        let end = cal.date(from: DateComponents(year: 2026, month: 12, day: 1))!
        var plan = SpendingPlan(limit: Money(minorUnits: 100_000, currencyCode: "GBP"), start: start, end: end)
        let withoutSetAside = PaydayForecast.compute(plan: plan, payments: [], bills: [], now: now, calendar: cal)
        plan.setAside = 25_000
        let withSetAside = PaydayForecast.compute(plan: plan, payments: [], bills: [], now: now, calendar: cal)
        #expect(withSetAside.projectedLeft == withoutSetAside.projectedLeft - 25_000)
    }

    @Test("Tier 3: Morning reminder before 8 AM uses remainingToday instead of full dailyAmount")
    func morningReminderBefore8AMUsesRemainingToday() throws {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(secondsFromGMT: 0)!
        let start = cal.date(from: DateComponents(year: 2026, month: 11, day: 1))!
        let earlyMorning = cal.date(from: DateComponents(year: 2026, month: 11, day: 10, hour: 7, minute: 0))!
        let end = cal.date(from: DateComponents(year: 2026, month: 11, day: 20))!
        let card = Card(name: "Main", currencyCode: "GBP", tint: .violet, openingBalance: 100_000)
        let plan = SpendingPlan(limit: Money(minorUnits: 100_000, currencyCode: "GBP"), start: start, end: end)
        let coffee = Payment(amount: Money(minorUnits: 1_500, currencyCode: "GBP"), category: .groceries, cardID: card.id, note: "Coffee", date: earlyMorning)
        let store = MoneyStore(
            snapshot: MoneySnapshot(cards: [card], payments: [coffee], bills: [], plan: plan, checkItems: []),
            now: earlyMorning,
            calendar: cal
        )
        #expect(store.allowance.dailyAmount == 10_000)
        #expect(store.allowance.remainingToday == 8_500)

        let request = try #require(Reminders.morningRequest(for: store))
        #expect(request.content.body.contains("85"))
        #expect(!request.content.body.contains("100"))
    }

    @Test("Tier 3: Editing a newly-saved payment during the Undo window clears Undo")
    func editingNewlySavedPaymentClearsUndo() throws {
        let store = MoneyStore.sample()
        let cardID = try #require(store.cards.first?.id)
        var payment = Payment(amount: Money(minorUnits: 500, currencyCode: store.currencyCode), category: .groceries, cardID: cardID, note: "Tea", date: store.now)
        #expect(store.save(payment))
        #expect(store.lastChange?.payment.id == payment.id)

        payment.note = "Green tea"
        #expect(store.save(payment))
        #expect(store.lastChange == nil)
    }
}
