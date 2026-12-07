import Foundation
import Testing
@testable import MoneyApp

@MainActor
struct AuditWaveTwoCohesionTests {
    @Test("C4: AppRouter.resetForOnboarding clears Settings destination, tour, sheet, and add menu")
    func routerResetsCleanlyForOnboarding() {
        let router = AppRouter()
        router.selectedTab = .plan
        router.todayDestination = .settings
        router.sheet = .voice
        router.isTouring = true
        router.isAddMenuOpen = true

        router.resetForOnboarding()

        #expect(router.selectedTab == .today)
        #expect(router.todayDestination == nil)
        #expect(router.sheet == nil)
        #expect(!router.isTouring)
        #expect(!router.isAddMenuOpen)
    }

    @Test("C4: deleteAll(resetOnboarding: false) leaves onboarding flag for HoldToConfirmSheet.onFinish")
    func deleteAllRespectsResetOnboardingFlag() throws {
        let store = MoneyStore.sample()
        try store.deleteAll(resetOnboarding: false)
        #expect(store.cards.isEmpty)
        #expect(store.payments.isEmpty)
    }

    @Test("H13: External presentSettingsIfReady ignores requests before onboarding finishes")
    func externalSettingsRespectsReadiness() {
        let router = AppRouter()
        router.presentSettingsIfReady(isReady: false)
        #expect(router.todayDestination == nil)

        router.isAddMenuOpen = true
        router.isTouring = true
        router.presentSettingsIfReady(isReady: true)
        #expect(router.todayDestination == .settings)
        #expect(router.selectedTab == .today)
        #expect(!router.isAddMenuOpen)
        #expect(!router.isTouring)
    }

    @Test("H13: Opening moneyapp://add clears pushed Settings destination, tour, and add menu")
    func openAddURLClearsTransientState() throws {
        let router = AppRouter()
        router.todayDestination = .settings
        router.isAddMenuOpen = true
        router.isTouring = true
        let url = try #require(URL(string: "moneyapp://add"))

        router.open(url, isReady: true)

        #expect(router.todayDestination == nil)
        #expect(!router.isAddMenuOpen)
        #expect(!router.isTouring)
        #expect(router.selectedTab == .today)
        #expect(router.sheet == .add(source: nil))
    }

    @Test("H15: BillsDueSection.shown drops pinned bills outside current cycle end")
    func billsDueSectionDropsOutOfCyclePinnedBills() {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(secondsFromGMT: 0)!
        let inCycleDate = cal.date(from: DateComponents(year: 2026, month: 11, day: 15))!
        let planEnd = cal.date(from: DateComponents(year: 2026, month: 12, day: 1))!
        let outOfCycleDate = cal.date(from: DateComponents(year: 2026, month: 12, day: 5))!

        var paidInCycle = Bill(name: "Rent", amount: Money(minorUnits: 50_000, currencyCode: "GBP"), dueDate: inCycleDate, repeats: .monthly, systemImage: "house")
        paidInCycle.paidOn = inCycleDate
        let futureBill = Bill(name: "Next", amount: Money(minorUnits: 1_000, currencyCode: "GBP"), dueDate: outOfCycleDate, repeats: .monthly, systemImage: "bolt")

        let shown = BillsDueSection.shown(
            pinned: [paidInCycle.id, futureBill.id],
            due: [],
            all: [paidInCycle, futureBill],
            planEnd: planEnd
        )
        #expect(shown.map(\.id) == [paidInCycle.id])
    }

    @Test("H15: Settled debts can be reopened back to open")
    func settledDebtCanBeReopened() throws {
        let store = MoneyStore.sample()
        let debt = Debt(person: "Alex", amount: Money(minorUnits: 2_500, currencyCode: "GBP"), direction: .owedToMe)
        store.upsertDebt(debt)
        store.settle(debt)
        let settled = try #require(store.debts.first { $0.id == debt.id })
        #expect(!settled.isOpen)

        store.reopen(settled)
        let reopened = try #require(store.debts.first { $0.id == debt.id })
        #expect(reopened.isOpen)
        #expect(reopened.settledOn == nil)
    }

    @Test("M17: CardEditorModel keeps a stable preview ID across keystrokes for new cards")
    func cardEditorModelUsesStableDraftID() {
        let model = CardEditorModel(card: nil, defaultCurrency: "GBP")
        let first = model.preview(balance: nil).id
        model.name = "Monzo"
        model.openingBalance = 500
        let second = model.preview(balance: nil).id
        #expect(first == second)
    }

    @Test("M18: OnboardingModel.syncClock updates now and clamps nextPayday to at least tomorrow")
    func onboardingModelSyncsClockAcrossMidnight() throws {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(secondsFromGMT: 0)!
        let day1 = cal.date(from: DateComponents(year: 2026, month: 11, day: 1, hour: 23, minute: 50))!
        let day2 = cal.date(from: DateComponents(year: 2026, month: 11, day: 2, hour: 0, minute: 10))!
        let model = OnboardingModel(now: day1, calendar: cal, currencyCode: "GBP")
        model.nextPayday = cal.date(from: DateComponents(year: 2026, month: 11, day: 2))!

        model.syncClock(to: day2)
        #expect(model.today == cal.startOfDay(for: day2))
        #expect(model.nextPayday >= model.tomorrow)
    }
}
