import CloudKit
import Foundation
import Testing
@testable import MoneyApp

@MainActor
struct AuditWaveOneFinancialTests {
    private static func gbp(_ minorUnits: Int) -> Money {
        Money(minorUnits: minorUnits, currencyCode: "GBP")
    }

    private static func utcCalendar() -> Calendar {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(secondsFromGMT: 0)!
        return cal
    }

    private static func calendar(id: String) -> Calendar {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: id)!
        return cal
    }

    private static func date(_ year: Int, _ month: Int, _ day: Int, hour: Int = 12, calendar: Calendar) -> Date {
        calendar.date(from: DateComponents(year: year, month: month, day: day, hour: hour))!
    }

    private static func snapshot(
        cards: [Card],
        payments: [Payment] = [],
        bills: [Bill] = [],
        plan: SpendingPlan,
        checkItems: [CheckItem] = []
    ) -> MoneySnapshot {
        MoneySnapshot(cards: cards, payments: payments, bills: bills, plan: plan, checkItems: checkItems)
    }

    // MARK: - C1: deleteCard preserves surviving transfer leg

    @Test("C1: Deleting tracked destination card preserves same-cycle transfer debit on spendable source card and plan.limit")
    func deleteTrackedDestinationPreservesSpendableSourceSameCycle() {
        let cal = Self.utcCalendar()
        let start = Self.date(2026, 11, 1, hour: 0, calendar: cal)
        let now = Self.date(2026, 11, 10, hour: 12, calendar: cal)
        let end = Self.date(2026, 12, 1, hour: 0, calendar: cal)

        let spendable = Card(name: "Current", currencyCode: "GBP", tint: .violet, openingBalance: 100_000, isSpendable: true)
        let savings = Card(name: "Savings", currencyCode: "GBP", tint: .ocean, openingBalance: 0, isSpendable: false)
        var plan = SpendingPlan(limit: Self.gbp(100_000), start: start, end: end, rhythm: .monthly, monthlyAnchorDay: 1)
        plan.cycleOpeningCash = 100_000

        let transfer = Payment(
            kind: .move,
            amount: Self.gbp(30_000),
            planAmount: Self.gbp(30_000),
            category: .other,
            cardID: spendable.id,
            note: "To savings",
            date: now,
            destinationCardID: savings.id,
            destinationAmount: Self.gbp(30_000)
        )
        let store = MoneyStore(
            snapshot: Self.snapshot(cards: [spendable, savings], payments: [transfer], plan: plan),
            now: now,
            calendar: cal
        )
        store.syncDerivedLimit()
        let balanceBefore = store.balance(of: spendable)
        let limitBefore = store.plan.limit
        let dailyBefore = store.allowance.dailyAmount
        #expect(balanceBefore.minorUnits == 70_000)
        #expect(limitBefore.minorUnits == 70_000)

        store.deleteCard(id: savings.id)

        let surviving = store.card(id: spendable.id)!
        #expect(store.balance(of: surviving) == balanceBefore)
        #expect(store.plan.limit == limitBefore)
        #expect(store.allowance.dailyAmount == dailyBefore)
        #expect(store.payments.isEmpty)
    }

    @Test("C1: Deleting tracked source card preserves same-cycle transfer credit on spendable destination card and plan.limit")
    func deleteTrackedSourcePreservesSpendableDestinationSameCycle() {
        let cal = Self.utcCalendar()
        let start = Self.date(2026, 11, 1, hour: 0, calendar: cal)
        let now = Self.date(2026, 11, 10, hour: 12, calendar: cal)
        let end = Self.date(2026, 12, 1, hour: 0, calendar: cal)

        let savings = Card(name: "Savings", currencyCode: "GBP", tint: .ocean, openingBalance: 50_000, isSpendable: false)
        let spendable = Card(name: "Current", currencyCode: "GBP", tint: .violet, openingBalance: 40_000, isSpendable: true)
        var plan = SpendingPlan(limit: Self.gbp(40_000), start: start, end: end, rhythm: .monthly, monthlyAnchorDay: 1)
        plan.cycleOpeningCash = 40_000

        let transfer = Payment(
            kind: .move,
            amount: Self.gbp(20_000),
            planAmount: Self.gbp(20_000),
            category: .other,
            cardID: savings.id,
            note: "From savings",
            date: now,
            destinationCardID: spendable.id,
            destinationAmount: Self.gbp(20_000)
        )
        let store = MoneyStore(
            snapshot: Self.snapshot(cards: [savings, spendable], payments: [transfer], plan: plan),
            now: now,
            calendar: cal
        )
        store.syncDerivedLimit()
        let balanceBefore = store.balance(of: spendable)
        let limitBefore = store.plan.limit
        #expect(balanceBefore.minorUnits == 60_000)
        #expect(limitBefore.minorUnits == 60_000)

        store.deleteCard(id: savings.id)

        let surviving = store.card(id: spendable.id)!
        #expect(store.balance(of: surviving) == balanceBefore)
        #expect(store.plan.limit == limitBefore)
    }

    @Test("C1: Deleting spendable source card preserves tracked destination balance and updates spendable pool")
    func deleteSpendableSourcePreservesTrackedDestination() {
        let cal = Self.utcCalendar()
        let start = Self.date(2026, 11, 1, hour: 0, calendar: cal)
        let now = Self.date(2026, 11, 10, hour: 12, calendar: cal)
        let end = Self.date(2026, 12, 1, hour: 0, calendar: cal)

        let spendable = Card(name: "Current", currencyCode: "GBP", tint: .violet, openingBalance: 100_000, isSpendable: true)
        let tracked = Card(name: "Savings", currencyCode: "GBP", tint: .ocean, openingBalance: 10_000, isSpendable: false)
        var plan = SpendingPlan(limit: Self.gbp(100_000), start: start, end: end, rhythm: .monthly, monthlyAnchorDay: 1)
        plan.cycleOpeningCash = 100_000

        let transfer = Payment(
            kind: .move,
            amount: Self.gbp(25_000),
            planAmount: Self.gbp(25_000),
            category: .other,
            cardID: spendable.id,
            date: now,
            destinationCardID: tracked.id,
            destinationAmount: Self.gbp(25_000)
        )
        let store = MoneyStore(
            snapshot: Self.snapshot(cards: [spendable, tracked], payments: [transfer], plan: plan),
            now: now,
            calendar: cal
        )
        #expect(store.balance(of: tracked).minorUnits == 35_000)

        store.deleteCard(id: spendable.id)

        let surviving = store.card(id: tracked.id)!
        #expect(store.balance(of: surviving).minorUnits == 35_000)
        #expect(store.plan.limit.minorUnits == 0)
    }

    @Test("C1: Prior-cycle transfers preserve cycleOpeningCash, plan.limit, and surviving balance on card deletion")
    func deleteCardPreservesPriorCycleTransferInOpeningCash() {
        let cal = Self.utcCalendar()
        let prior = Self.date(2026, 10, 15, hour: 12, calendar: cal)
        let start = Self.date(2026, 11, 1, hour: 0, calendar: cal)
        let now = Self.date(2026, 11, 10, hour: 12, calendar: cal)
        let end = Self.date(2026, 12, 1, hour: 0, calendar: cal)

        let spendable = Card(name: "Current", currencyCode: "GBP", tint: .violet, openingBalance: 100_000, isSpendable: true)
        let savings = Card(name: "Savings", currencyCode: "GBP", tint: .ocean, openingBalance: 0, isSpendable: false)
        var plan = SpendingPlan(limit: Self.gbp(70_000), start: start, end: end, rhythm: .monthly, monthlyAnchorDay: 1)
        plan.cycleOpeningCash = 70_000

        let priorTransfer = Payment(
            kind: .move,
            amount: Self.gbp(30_000),
            planAmount: Self.gbp(30_000),
            category: .other,
            cardID: spendable.id,
            date: prior,
            destinationCardID: savings.id,
            destinationAmount: Self.gbp(30_000)
        )
        let store = MoneyStore(
            snapshot: Self.snapshot(cards: [spendable, savings], payments: [priorTransfer], plan: plan),
            now: now,
            calendar: cal
        )
        store.refreshOpeningCash()
        store.syncDerivedLimit()
        #expect(store.plan.cycleOpeningCash == 70_000)
        #expect(store.plan.limit.minorUnits == 70_000)

        store.deleteCard(id: savings.id)

        let surviving = store.card(id: spendable.id)!
        #expect(store.balance(of: surviving).minorUnits == 70_000)
        #expect(store.plan.cycleOpeningCash == 70_000)
        #expect(store.plan.limit.minorUnits == 70_000)
    }

    // MARK: - C2: Timezone & DST cycle rollover safety

    @Test("C2: Westward travel (London → New York) never creates a 1-day monthly cycle")
    func westwardTravelAvoidsOneDayCycle() throws {
        let london = Self.calendar(id: "Europe/London")
        let newYork = Self.calendar(id: "America/New_York")
        let startUTC = Self.date(2026, 11, 1, hour: 0, calendar: london)
        let endUTC = Self.date(2026, 12, 1, hour: 0, calendar: london) // Nov 30 19:00 EST
        let plan = SpendingPlan(limit: Self.gbp(100_000), start: startUTC, end: endUTC, rhythm: .monthly, monthlyAnchorDay: 1)
        let card = Card(name: "Main", currencyCode: "GBP", tint: .violet, openingBalance: 100_000)
        let nowNY = Self.date(2026, 11, 30, hour: 20, calendar: newYork)

        let rolled = try #require(CycleRoller.roll(plan: plan, bills: [], payments: [], cards: [card], now: nowNY, calendar: newYork))
        let cycleDays = rolled.plan.days(calendar: newYork)
        #expect(cycleDays >= 28)
        #expect(newYork.component(.day, from: rolled.plan.end) == 1)
        #expect(newYork.component(.month, from: rolled.plan.end) == 1)
        #expect(rolled.plan.start == newYork.startOfDay(for: rolled.plan.start))
    }

    @Test("C2: Eastward travel (New York → Tokyo) normalizes plan.start so payday-morning payments are counted")
    func eastwardTravelIncludesPaydayMorningPayments() throws {
        let newYork = Self.calendar(id: "America/New_York")
        let tokyo = Self.calendar(id: "Asia/Tokyo")
        let startNY = Self.date(2026, 11, 1, hour: 0, calendar: newYork)
        let endNY = Self.date(2026, 12, 1, hour: 0, calendar: newYork) // Dec 1 14:00 JST
        let plan = SpendingPlan(limit: Self.gbp(100_000), start: startNY, end: endNY, rhythm: .monthly, monthlyAnchorDay: 1)
        let card = Card(name: "Main", currencyCode: "GBP", tint: .violet, openingBalance: 100_000)

        let morningTokyo = Self.date(2026, 12, 1, hour: 10, calendar: tokyo)
        let coffee = Payment(amount: Self.gbp(500), category: .groceries, cardID: card.id, note: "Coffee", date: morningTokyo)

        let rolled = try #require(CycleRoller.roll(plan: plan, bills: [], payments: [coffee], cards: [card], now: morningTokyo, calendar: tokyo))
        #expect(rolled.plan.start == tokyo.startOfDay(for: morningTokyo))
        #expect(rolled.plan.contains(coffee.date))
        // Payday-morning payment belongs to the new cycle, not the archived summary.
        #expect(rolled.archived.first?.spent.minorUnits == 0)
        let allowance = AllowanceCalculator.compute(plan: rolled.plan, payments: [coffee], bills: [], now: morningTokyo, calendar: tokyo)
        #expect(allowance.spentToday == 500)
    }

    @Test("C2: DST spring-forward and fall-back preserve exact monthly, weekly, and biweekly boundaries")
    func dstAndShortRhythmsRollCleanly() throws {
        let ny = Self.calendar(id: "America/New_York")
        // Spring forward: March 8, 2026 in America/New_York
        let weeklyStart = Self.date(2026, 3, 2, hour: 0, calendar: ny)
        let weeklyEnd = Self.date(2026, 3, 9, hour: 0, calendar: ny)
        let weeklyPlan = SpendingPlan(limit: Self.gbp(20_000), start: weeklyStart, end: weeklyEnd, rhythm: .weekly)
        let card = Card(name: "Main", currencyCode: "GBP", tint: .violet, openingBalance: 20_000)
        let weeklyRolled = try #require(CycleRoller.roll(plan: weeklyPlan, bills: [], payments: [], cards: [card], now: weeklyEnd, calendar: ny))
        #expect(weeklyRolled.plan.days(calendar: ny) == 7)

        let biweeklyStart = Self.date(2026, 3, 1, hour: 0, calendar: ny)
        let biweeklyEnd = Self.date(2026, 3, 15, hour: 0, calendar: ny)
        let biweeklyPlan = SpendingPlan(limit: Self.gbp(40_000), start: biweeklyStart, end: biweeklyEnd, rhythm: .everyTwoWeeks)
        let biweeklyRolled = try #require(CycleRoller.roll(plan: biweeklyPlan, bills: [], payments: [], cards: [card], now: biweeklyEnd, calendar: ny))
        #expect(biweeklyRolled.plan.days(calendar: ny) == 14)

        // Fall back: November 1, 2026 in America/New_York
        let fallStart = Self.date(2026, 10, 1, hour: 0, calendar: ny)
        let fallEnd = Self.date(2026, 11, 1, hour: 0, calendar: ny)
        let monthlyPlan = SpendingPlan(limit: Self.gbp(100_000), start: fallStart, end: fallEnd, rhythm: .monthly, monthlyAnchorDay: 1)
        let monthlyRolled = try #require(CycleRoller.roll(plan: monthlyPlan, bills: [], payments: [], cards: [card], now: fallEnd, calendar: ny))
        #expect(monthlyRolled.plan.days(calendar: ny) == 30)
        #expect(ny.component(.day, from: monthlyRolled.plan.end) == 1)
    }

    // MARK: - C6: Shared Plans feature flag

    @Test("C6: Shared Plans feature flag is disabled and prevents syncSharedPlan() from starting")
    func sharedPlanSyncIsGatedOff() async {
        #expect(!SharedPlanService.isFeatureEnabled)
        let sharing = SharedPlanService(state: .init(role: .owner, zoneName: "SharedPlan", zoneOwnerName: "me", planName: "Us", joinedOn: .now))
        let store = MoneyStore(snapshot: MoneyStore.sample().snapshot, sharing: sharing)
        #expect(store.sharing.isActive)
        await store.syncSharedPlan()
        #expect(!store.sharing.isSyncing)
        #expect(store.sharing.lastError == nil)
    }

    // MARK: - H1 & H2: Foreign-currency rates in PlanView preview & ChartsModel

    @Test("H1 & H2: Foreign-currency bill without planValuation uses rates in AllowanceCalculator and ChartsModel without Int.max overflow")
    func foreignBillUsesRatesAndBoundedHoldInCharts() {
        let cal = Self.utcCalendar()
        let start = Self.date(2026, 11, 1, hour: 0, calendar: cal)
        let now = Self.date(2026, 11, 10, hour: 12, calendar: cal)
        let end = Self.date(2026, 12, 1, hour: 0, calendar: cal)
        let card = Card(name: "Main", currencyCode: "GBP", tint: .violet, openingBalance: 100_000)
        var plan = SpendingPlan(limit: Self.gbp(100_000), start: start, end: end, rhythm: .monthly)
        plan.cycleOpeningCash = 100_000
        let eurBill = Bill(name: "Hosting", amount: Money(minorUnits: 10_000, currencyCode: "EUR"), dueDate: Self.date(2026, 11, 20, calendar: cal), repeats: .monthly, systemImage: "bolt")

        let store = MoneyStore(
            snapshot: Self.snapshot(cards: [card], bills: [eurBill], plan: plan),
            now: now,
            calendar: cal
        )
        store.rates = nil
        store.bills[0].planValuation = nil

        // Without rates: ChartsModel holds at most plan.spendable (100_000), never Int.max.
        let withoutRates = store.chartsModel(offset: 0, customRange: nil)
        #expect(withoutRates.utilization?.overBy == 0)
        #expect(withoutRates.utilization?.reserved == 100_000)
        #expect(withoutRates.utilization?.remaining == 0)

        // With rates: ChartsModel and AllowanceCalculator both value the EUR bill at £50 (rate 2.0).
        store.rates = RateTable(base: "GBP", rates: ["GBP": 1, "EUR": 2], updatedAt: now)
        let withRates = store.chartsModel(offset: 0, customRange: nil)
        #expect(withRates.utilization?.reserved == 5_000)
        #expect(withRates.utilization?.remaining == 95_000)
        let preview = AllowanceCalculator.compute(plan: store.plan, payments: store.payments, bills: store.bills, now: store.now, calendar: store.calendar, rates: store.rates)
        #expect(preview.dailyAmount == store.allowance.dailyAmount)
        #expect(preview.dailyAmount > 0)
    }

    // MARK: - H3: CloudRecords pending FX payment

    @Test("H3: Pending FX payment with planAmount 0 keeps planRate nil on partner device")
    func cloudRecordsPendingFXKeepsNilPlanRate() throws {
        let zoneID = CKRecordZone.ID(zoneName: "SharedPlan", ownerName: CKCurrentUserDefaultName)
        let pending = Payment(
            amount: Money(minorUnits: 5_000, currencyCode: "EUR"),
            planAmount: Money.zero("GBP"),
            category: .groceries,
            cardID: UUID(),
            note: "Dinner",
            date: .now
        )
        let record = CloudRecords.record(for: pending, addedBy: "Alex", zoneID: zoneID)
        let decoded = try #require(CloudRecords.payment(from: record, remoteCardID: SharedPlanService.remoteCardID))
        #expect(decoded.planRate == nil)
        #expect(decoded.isConversionPending(planCurrency: "GBP"))
    }

    // MARK: - H4: App Intents onboarding gate

    @Test("H4: App Intents refuse to run before onboarding finishes or when cards are empty")
    func appIntentsRequireCompletedOnboarding() {
        let sampleStore = MoneyStore.sample()
        #expect(!SpendTodayIntent.isReady(in: sampleStore, hasFinishedOnboarding: false))
        #expect(!LogPaymentIntent.isReady(in: sampleStore, hasFinishedOnboarding: false))
        #expect(!CatchApplePayIntent.isReady(in: sampleStore, hasFinishedOnboarding: false))

        #expect(SpendTodayIntent.isReady(in: sampleStore, hasFinishedOnboarding: true))
        #expect(LogPaymentIntent.isReady(in: sampleStore, hasFinishedOnboarding: true))
        #expect(CatchApplePayIntent.isReady(in: sampleStore, hasFinishedOnboarding: true))

        sampleStore.cards = []
        #expect(!SpendTodayIntent.isReady(in: sampleStore, hasFinishedOnboarding: true))
        #expect(!LogPaymentIntent.isReady(in: sampleStore, hasFinishedOnboarding: true))
        #expect(!CatchApplePayIntent.isReady(in: sampleStore, hasFinishedOnboarding: true))
    }

    // MARK: - H5: Overflow safety in NetWorth & ChartsModel.weekendShare

    @Test("H5: NetWorth and ChartsModel.weekendShare clamp instead of trapping on extreme values")
    func netWorthAndWeekendShareDoNotOverflow() {
        let huge = Money(minorUnits: Int.max - 10, currencyCode: "GBP")
        let nw = NetWorth.compute(
            cardBalances: [huge, huge],
            things: [OwnedThing(name: "House", value: huge)],
            debts: [Debt(person: "A", amount: huge, direction: .owedToMe)],
            currencyCode: "GBP"
        )
        #expect(nw.total == Int.max)

        let cal = Self.utcCalendar()
        let start = Self.date(2026, 11, 1, hour: 0, calendar: cal)
        let sat = Self.date(2026, 11, 7, hour: 12, calendar: cal)
        let sun = Self.date(2026, 11, 8, hour: 12, calendar: cal)
        let end = Self.date(2026, 12, 1, hour: 0, calendar: cal)
        let card = Card(name: "Main", currencyCode: "GBP", tint: .violet, openingBalance: 100_000)
        let plan = SpendingPlan(limit: Self.gbp(100_000), start: start, end: end)
        let p1 = Payment(amount: Money(minorUnits: Int.max / 2, currencyCode: "GBP"), category: .groceries, cardID: card.id, date: sat)
        let p2 = Payment(amount: Money(minorUnits: Int.max / 2, currencyCode: "GBP"), category: .groceries, cardID: card.id, date: sun)
        let store = MoneyStore(snapshot: Self.snapshot(cards: [card], payments: [p1, p2], plan: plan), now: sun, calendar: cal)
        let model = store.chartsModel(offset: 0, customRange: nil)
        #expect(model.weekendShare(calendar: cal) == 1.0)
    }

    // MARK: - M1: setAside re-clamping

    @Test("M1: Shrinking spendable cash via setSpendable or deleteCard re-clamps plan.setAside")
    func shrinkingSpendableCashClampsSetAside() {
        let cal = Self.utcCalendar()
        let start = Self.date(2026, 11, 1, hour: 0, calendar: cal)
        let now = Self.date(2026, 11, 10, hour: 12, calendar: cal)
        let end = Self.date(2026, 12, 1, hour: 0, calendar: cal)
        let big = Card(name: "Big", currencyCode: "GBP", tint: .violet, openingBalance: 70_000, isSpendable: true)
        let small = Card(name: "Small", currencyCode: "GBP", tint: .ocean, openingBalance: 30_000, isSpendable: true)
        var plan = SpendingPlan(limit: Self.gbp(100_000), start: start, end: end, rhythm: .monthly)
        plan.cycleOpeningCash = 100_000
        let store = MoneyStore(snapshot: Self.snapshot(cards: [big, small], plan: plan), now: now, calendar: cal)

        store.setAside(50_000)
        #expect(store.plan.setAside == 50_000)

        store.setSpendable(false, forCardID: big.id)
        #expect(store.plan.limit.minorUnits == 30_000)
        #expect((store.plan.setAside ?? 0) <= 30_000)
        #expect(store.plan.spendable >= 0)
    }

    // MARK: - M2: isWriteBlocked guards

    @Test("M2: Write-blocked store refuses mutations across cards, plan, debts, things, and check items")
    func writeBlockedStoreRefusesMutations() throws {
        let base = MoneyStore.sample()
        let item = CheckItem(amount: Self.gbp(500), merchant: "Cafe", source: .applePay, suggestedCategory: .groceries, suggestedCardID: base.cards[0].id, date: base.now)
        var snap = base.snapshot
        snap.checkItems = [item]
        let store = MoneyStore(
            snapshot: snap,
            now: base.now,
            calendar: base.calendar,
            loadFailure: MoneyStore.LoadFailure(reason: "Damaged file", keptAs: "damaged.json")
        )
        #expect(store.isWriteBlocked)

        let cardsBefore = store.cards
        let planBefore = store.plan
        let debtsBefore = store.debts
        let thingsBefore = store.things
        let checksBefore = store.checkItems
        let paymentsBefore = store.payments

        store.upsertCard(Card(name: "New", currencyCode: "GBP", tint: .mint, openingBalance: 100))
        store.setSpendable(false, forCardID: store.cards[0].id)
        store.updatePlan(payday: try #require(store.calendar.date(byAdding: .day, value: 10, to: store.now)), rhythm: .weekly)
        store.setAside(1_000)
        store.upsertDebt(Debt(person: "Pat", amount: Self.gbp(100), direction: .iOwe))
        if let firstDebt = store.debts.first {
            store.settle(firstDebt)
            store.deleteDebt(firstDebt)
        }
        store.upsertThing(OwnedThing(name: "Bike", value: Self.gbp(10_000)))
        if let firstThing = store.things.first { store.deleteThing(firstThing) }
        store.confirm(item)
        store.reject(item)
        store.confirmAll()

        #expect(store.cards == cardsBefore)
        #expect(store.plan == planBefore)
        #expect(store.debts == debtsBefore)
        #expect(store.things == thingsBefore)
        #expect(store.checkItems == checksBefore)
        #expect(store.payments == paymentsBefore)
    }

    // MARK: - M3: SharedPlanService upload candidates

    @Test("M3: Previously uploaded payment edited to a prior cycle stays in uploadCandidates")
    func uploadedPaymentMovedToPriorCycleStillUploads() {
        let cal = Self.utcCalendar()
        let joined = Self.date(2026, 10, 1, hour: 0, calendar: cal)
        let priorDate = Self.date(2026, 10, 20, hour: 12, calendar: cal)
        let cycleStart = Self.date(2026, 11, 1, hour: 0, calendar: cal)
        let cycleEnd = Self.date(2026, 12, 1, hour: 0, calendar: cal)
        let plan = SpendingPlan(limit: Self.gbp(100_000), start: cycleStart, end: cycleEnd)

        let movedBack = Payment(amount: Self.gbp(1_200), category: .groceries, cardID: UUID(), note: "Lunch", date: priorDate)
        var state = SharedPlanService.State(role: .owner, zoneName: "SharedPlan", zoneOwnerName: "me", planName: "Us", joinedOn: joined)
        state.uploaded[movedBack.id] = "old-signature"

        let candidates = SharedPlanService.uploadCandidates(payments: [movedBack], plan: plan, state: state)
        #expect(candidates.map(\.id) == [movedBack.id])
    }

    // MARK: - M4: CSVImporter whole-word in/out matching

    @Test("M4: CSVImporter does not flip Dining/Shopping/Online/Point of sale expenses into income")
    func csvImporterWholeWordSignMatching() {
        let columns = CSVImporter.Columns(header: ["date", "description", "amount", "type"])
        for expenseType in ["Dining", "Shopping", "Online", "Point of sale", "Standing order"] {
            let signed = CSVImporter.signedAmount(["2026-11-10", "Merchant", "-45.00", expenseType], columns: columns, fractionDigits: 2)
            #expect(signed == -4_500, "Type '\(expenseType)' should keep negative sign")
        }
        let payout = CSVImporter.signedAmount(["2026-11-10", "Refund", "45.00", "Payout"], columns: columns, fractionDigits: 2)
        #expect(payout == 4_500)

        let moneyIn = CSVImporter.signedAmount(["2026-11-10", "Salary", "45.00", "Money in"], columns: columns, fractionDigits: 2)
        #expect(moneyIn == 4_500)
        let moneyOut = CSVImporter.signedAmount(["2026-11-10", "Shop", "45.00", "Money out"], columns: columns, fractionDigits: 2)
        #expect(moneyOut == -4_500)
    }

    // MARK: - M5: WidgetSnapshot Day 3+ pool math & backwards compatibility

    @Test("M5: WidgetSnapshot decodes legacy JSON without tomorrowRemainingPool and recomputes Day 3+ from pool")
    func widgetSnapshotDay3RolloverAndLegacyDecode() throws {
        let cal = Self.utcCalendar()
        let day1 = Self.date(2026, 11, 1, hour: 0, calendar: cal)
        let cycleEnd = Self.date(2026, 11, 11, hour: 0, calendar: cal) // 10 days

        // Legacy JSON (no tomorrowRemainingPool key)
        let legacyJSON = """
        {
            "day": \(day1.timeIntervalSinceReferenceDate),
            "currencyCode": "GBP",
            "fractionDigits": 2,
            "dailyAmount": 10000,
            "remainingToday": 10000,
            "tomorrowAmount": 11111,
            "daysUntilPayday": 10,
            "cycleEnd": \(cycleEnd.timeIntervalSinceReferenceDate)
        }
        """
        let legacy = try JSONDecoder().decode(WidgetSnapshot.self, from: Data(legacyJSON.utf8))
        #expect(legacy.tomorrowRemainingPool == nil)
        let legacyDay2 = legacy.rolledOver(to: Self.date(2026, 11, 2, hour: 0, calendar: cal), calendar: cal)
        #expect(legacyDay2.dailyAmount == 11_111)

        // New snapshot with tomorrowRemainingPool = £1,000.00 (100_000 minor units)
        let modern = WidgetSnapshot(
            day: day1,
            currencyCode: "GBP",
            fractionDigits: 2,
            dailyAmount: 10_000,
            remainingToday: 10_000,
            tomorrowAmount: 11_111,
            tomorrowRemainingPool: 100_000,
            daysUntilPayday: 10,
            cycleEnd: cycleEnd
        )
        let day2 = modern.rolledOver(to: Self.date(2026, 11, 2, hour: 0, calendar: cal), calendar: cal)
        #expect(day2.daysUntilPayday == 9)
        #expect(day2.dailyAmount == 11_111)

        let day9 = modern.rolledOver(to: Self.date(2026, 11, 9, hour: 0, calendar: cal), calendar: cal)
        #expect(day9.daysUntilPayday == 2)
        #expect(day9.dailyAmount == 50_000)
        #expect(day9.remainingToday == 50_000)
    }

    // MARK: - M6: catchPayment & markPaid card selection

    @Test("M6: catchPayment matches tracked card in same currency and markPaid prefers spendable card")
    func catchPaymentAndMarkPaidCardSelection() throws {
        let cal = Self.utcCalendar()
        let start = Self.date(2026, 11, 1, hour: 0, calendar: cal)
        let now = Self.date(2026, 11, 10, hour: 12, calendar: cal)
        let end = Self.date(2026, 12, 1, hour: 0, calendar: cal)

        let gbpDefault = Card(name: "GBP", currencyCode: "GBP", tint: .violet, openingBalance: 100_000, isSpendable: true)
        let eurTracked = Card(name: "EUR Credit", currencyCode: "EUR", tint: .ink, openingBalance: 0, isSpendable: false)
        let eurSpendable = Card(name: "EUR Cash", currencyCode: "EUR", tint: .mint, openingBalance: 50_000, isSpendable: true)
        let plan = SpendingPlan(limit: Self.gbp(100_000), start: start, end: end)
        let rates = RateTable(base: "GBP", rates: ["GBP": 1, "EUR": 1.2], updatedAt: now)

        // 1. Only tracked EUR card exists: catchPayment picks eurTracked (not gbpDefault) so confirm succeeds.
        let store1 = MoneyStore(snapshot: Self.snapshot(cards: [gbpDefault, eurTracked], plan: plan), now: now, calendar: cal)
        store1.rates = rates
        #expect(store1.catchPayment(amount: Money(minorUnits: 1_200, currencyCode: "EUR"), merchant: "Bistro"))
        let caught = try #require(store1.checkItems.first)
        #expect(caught.suggestedCardID == eurTracked.id)
        store1.confirm(caught)
        #expect(store1.checkItems.isEmpty)
        #expect(store1.payments.count == 1)

        // 2. Both tracked and spendable EUR cards exist (tracked listed first): markPaid picks eurSpendable.
        var eurBill = Bill(name: "Phone", amount: Money(minorUnits: 2_000, currencyCode: "EUR"), dueDate: now, repeats: .monthly, systemImage: "phone")
        eurBill.planValuation = Self.gbp(1_667)
        let store2 = MoneyStore(snapshot: Self.snapshot(cards: [gbpDefault, eurTracked, eurSpendable], bills: [eurBill], plan: plan), now: now, calendar: cal)
        store2.rates = rates
        #expect(store2.markPaid(eurBill))
        #expect(store2.payments.first?.cardID == eurSpendable.id)
    }
}
