import Foundation
import Testing
@testable import MoneyApp

@MainActor
struct WaveTwoStateTests {
    private final class Disk: @unchecked Sendable {
        private let lock = NSLock()
        private var snapshots: [MoneySnapshot] = []
        func write(_ value: MoneySnapshot) { lock.withLock { snapshots.append(value) } }
        var count: Int { lock.withLock { snapshots.count } }
        var last: MoneySnapshot? { lock.withLock { snapshots.last } }
    }

    @Test func allSnapshotFieldsAreDirtyButClockIsNot() throws {
        let disk = Disk()
        let initial = MoneyStore.sample().snapshot
        let store = MoneyStore(snapshot: initial, writer: SnapshotWriter(save: { disk.write($0) }, remove: {}), snapshotIsPersisted: true)
        store.save()
        // Initialization may repair/materialize bills, which legitimately needs a write.
        let baseline = disk.count
        store.now = store.now.addingTimeInterval(60)
        store.save()
        #expect(disk.count == baseline)
        let card = try #require(store.cards.first)
        let amount = Money(minorUnits: 100, currencyCode: store.currencyCode)
        let summary = CycleSummary(start: store.plan.start, end: store.plan.end, limit: amount, spent: amount, billsPaid: 0, billsDue: 0)
        func changes(_ mutate: () -> Void) {
            let before = disk.count
            mutate()
            store.save()
            #expect(disk.count == before + 1)
            store.save()
            #expect(disk.count == before + 1)
        }
        changes { store.cards[0].name += " edited" }
        changes { store.payments.append(Payment(amount: amount, category: .groceries, cardID: card.id, date: store.now)) }
        changes { store.bills.removeAll() }
        changes { store.plan.setAside = 1 }
        changes { store.checkItems.append(CheckItem(amount: amount, merchant: "Test", source: .applePay, suggestedCategory: .groceries, suggestedCardID: card.id, date: store.now)) }
        changes { store.debts.append(Debt(person: "Sam", amount: amount, direction: .iOwe)) }
        changes { store.things.append(OwnedThing(name: "Bike", value: amount)) }
        changes { store.archivedCycles.append(summary) }
        changes { store.unseenCycleSummary = summary }
        changes { store.defaultCardID = card.id }
        #expect(disk.last?.unseenCycleSummary == summary)
        #expect(disk.last?.debts == store.debts)
        #expect(disk.last?.things == store.things)
        #expect(disk.last?.checkItems == store.checkItems)
    }

    @Test func queuedLocalChangeSurvivesBackgroundCommit() async throws {
        let disk = Disk()
        let store = MoneyStore(snapshot: MoneyStore.sample().snapshot, writer: SnapshotWriter(save: { disk.write($0) }, remove: {}))
        let amount = Money(minorUnits: 100, currencyCode: store.currencyCode)
        store.debts.append(Debt(person: "First", amount: amount, direction: .iOwe))
        store.persist()
        try await store.commitInBackground()
        #expect(store.hasUnsyncedWrite)
        store.things.append(OwnedThing(name: "Second", value: amount))
        store.persist(syncShared: false)
        try await store.commitInBackground(scheduleSharing: true)
        #expect(!store.hasUnsyncedWrite)
        #expect(disk.last?.debts == store.debts)
        #expect(disk.last?.things == store.things)
        let before = disk.count
        store.save()
        #expect(disk.count == before)
    }

    @Test func multiDayWidgetPresentation() throws {
        let calendar = Calendar(identifier: .gregorian)
        let day = calendar.startOfDay(for: Date(timeIntervalSince1970: 1_800_000_000))
        let later = try #require(calendar.date(byAdding: .day, value: 3, to: day))
        let end = try #require(calendar.date(byAdding: .day, value: 10, to: day))
        var snapshot = WidgetSnapshot.placeholder
        snapshot.day = day
        snapshot.daysUntilPayday = 10
        snapshot.cycleEnd = nil
        snapshot.nextBillDue = calendar.date(byAdding: .day, value: 1, to: day)
        let rolled = try #require(WidgetSnapshot.presentation(snapshot, at: later, calendar: calendar).snapshot)
        #expect(rolled.daysUntilPayday == 7)
        #expect(rolled.nextBillDue == nil)
        #expect(rolled.remainingToday == snapshot.tomorrowAmount)
        snapshot.cycleEnd = end
        snapshot.daysUntilPayday = 99
        #expect(snapshot.rolledOver(to: later, calendar: calendar).daysUntilPayday == 7)
        #expect(WidgetSnapshot.presentation(snapshot, at: end, calendar: calendar).isCycleOver)
    }

    @Test func equalElapsedComparisonAndCalendarPeriods() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        let start = try #require(calendar.date(from: DateComponents(year: 2026, month: 3, day: 1)))
        let end = try #require(calendar.date(byAdding: .month, value: 1, to: start))
        let prior = try #require(calendar.date(byAdding: .month, value: -1, to: start))
        let now = try #require(calendar.date(byAdding: .day, value: 9, to: start))
        let amount = Money(minorUnits: 100, currencyCode: "GBP")
        let card = UUID()
        var payments: [Payment] = []
        for day in 0..<10 {
            for anchor in [start, prior] {
                let date = try #require(calendar.date(byAdding: .day, value: day, to: anchor))
                payments.append(Payment(amount: amount, category: .groceries, cardID: card, date: date))
            }
        }
        payments.append(Payment(amount: Money(minorUnits: 9000, currencyCode: "GBP"), category: .groceries, cardID: card, date: try #require(calendar.date(byAdding: .day, value: 20, to: prior))))
        let current = DateInterval(start: start, end: end)
        let previous = DateInterval(start: prior, end: start)
        #expect(ChartsModel.fairComparison(payments: payments, current: current, previous: previous, now: now, calendar: calendar) == 0)
        var plan = SpendingPlan(limit: amount, start: start, end: end, rhythm: .monthly)
        #expect(ChartsModel.interval(offset: -1, plan: plan, calendar: calendar) == previous)
        plan.rhythm = nil
        #expect(ChartsModel.interval(offset: -1, plan: plan, calendar: calendar).duration == current.duration)
        let single = DateInterval(start: start, end: try #require(calendar.date(byAdding: .day, value: 1, to: start)))
        #expect(!PeriodSummary.periodTitle(interval: single, offset: -1, calendar: calendar).isEmpty)
    }

    @Test func chartsCustomRangeUsesInclusiveDaysAndNoCycleLimit() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        let start = try #require(calendar.date(from: DateComponents(year: 2026, month: 3, day: 1)))
        let end = try #require(calendar.date(byAdding: .day, value: 10, to: start))
        let store = MoneyStore(snapshot: MoneyStore.sample().snapshot, now: end, calendar: calendar)
        store.plan = SpendingPlan(limit: Money(minorUnits: 9000, currencyCode: "GBP"), start: start, end: end)
        let card = UUID()
        func payment(_ day: Int, _ units: Int, kind: Payment.Kind = .moneyOut) -> Payment {
            Payment(kind: kind, amount: Money(minorUnits: units, currencyCode: "GBP"), category: .groceries, cardID: card, date: start.addingTimeInterval(Double(day) * 86400 + 3600))
        }
        store.payments = [payment(0, 999), payment(1, 100), payment(3, 200), payment(3, 500, kind: .moneyIn), payment(4, 999)]
        let range = HistoryDateRange(start: start.addingTimeInterval(86400), end: start.addingTimeInterval(3 * 86400))
        let model = ChartsModel(store: store, customRange: range)
        #expect(model.totalSpent == 300)
        #expect(model.categorySlices.map(\.total) == [300])
        #expect(model.dailyTotals.map(\.total) == [100, 200])
        #expect(model.paymentCount == 3)
        #expect(model.trackedDays == 3)
        #expect(model.dailyAverage == 100)
        #expect(model.cycleLimit == nil)
        #expect(model.comparisonChange == nil)
        #expect(!model.isCurrentCycle)
        let reset = ChartsModel(store: store, offset: 0, customRange: nil)
        #expect(reset.isCurrentCycle)
        #expect(reset.offset == 0)
        #expect(reset.cycleLimit == 9000)
        #expect(reset.totalSpent == 2298)
    }

    @Test func chartsHistoricalLimitRequiresMatchingArchive() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        let start = try #require(calendar.date(from: DateComponents(year: 2026, month: 3, day: 1)))
        let end = try #require(calendar.date(byAdding: .month, value: 1, to: start))
        let store = MoneyStore(snapshot: MoneyStore.sample().snapshot, now: start, calendar: calendar)
        store.plan = SpendingPlan(limit: Money(minorUnits: 9000, currencyCode: "GBP"), start: start, end: end, rhythm: .monthly)
        store.archivedCycles = []
        #expect(ChartsModel(store: store, offset: -1).cycleLimit == nil)
        let prior = ChartsModel.interval(offset: -1, plan: store.plan, calendar: calendar)
        let limit = Money(minorUnits: 7000, currencyCode: "GBP")
        let spent = Money(minorUnits: 3000, currencyCode: "GBP")
        store.archivedCycles = [CycleSummary(start: prior.start, end: prior.end, limit: limit, spent: spent, billsPaid: 0, billsDue: 0)]
        #expect(ChartsModel(store: store, offset: -1).cycleLimit == 7000)
        #expect(ChartsModel(store: store, offset: -2).cycleLimit == nil)
        #expect(ChartsModel(store: store).cycleLimit == 9000)
    }

    @Test func chartsUtilizationCountsBillPaidTodayOnce() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        let start = try #require(calendar.date(from: DateComponents(year: 2026, month: 3, day: 1)))
        let today = start.addingTimeInterval(4 * 86400)
        let end = start.addingTimeInterval(10 * 86400)
        let store = MoneyStore(snapshot: MoneyStore.sample().snapshot, now: today, calendar: calendar)
        func money(_ units: Int) -> Money { Money(minorUnits: units, currencyCode: "GBP") }
        store.plan = SpendingPlan(limit: money(10000), start: start, end: end)
        store.plan.setAside = 1000
        let paid = Bill(name: "Paid today", amount: money(2000), dueDate: today, paidOn: today)
        store.bills = [paid, Bill(name: "Unpaid", amount: money(1500), dueDate: today)]
        store.payments = [
            Payment(amount: money(2000), category: .bills, cardID: UUID(), date: today, billID: paid.id),
            Payment(amount: money(500), category: .groceries, cardID: UUID(), date: today)
        ]
        let model = ChartsModel(store: store)
        let value = try #require(model.utilization)
        #expect(value.spent == 2500)
        #expect(value.reserved == 2500)
        #expect(value.remaining == 5000)
        #expect(value.overBy == 0)
        #expect(model.categorySlices.map(\.total).reduce(0, +) == model.totalSpent)
        #expect(ChartsModel(store: store, customRange: HistoryDateRange(start: start, end: today)).utilization == nil)
    }

    @Test func chartsUtilizationAndPaceBounds() throws {
        let over = try #require(ChartsModel.CycleUtilization(limit: 100, spent: 80, reserved: 40))
        #expect(over.remaining == 0)
        #expect(over.overBy == 20)
        #expect(ChartsModel.CycleUtilization(limit: 0, spent: 10, reserved: 0) == nil)
        #expect(ChartsModel.CycleUtilization(limit: nil, spent: 10, reserved: 0) == nil)
        #expect(ChartsModel.pace(limit: 1000, reserved: 100, dailyAverage: 50, days: 10, paidBills: 100) == 300)
        #expect(ChartsModel.pace(limit: 1000, reserved: 100, dailyAverage: 100, days: 10) == -100)
    }

    @Test func chartSharesIncludeSmallCategories() {
        let slices = [
            ChartsModel.Slice(category: .groceries, total: 970),
            ChartsModel.Slice(category: .bills, total: 29),
            ChartsModel.Slice(category: .other, total: 1)
        ]
        let shares = slices.map { ChartsModel.categoryShare($0, in: slices) }
        #expect(abs(shares.reduce(0, +) - 1) < 0.000001)
        #expect(shares[2] == 0.001)
        #expect(ChartsModel.categoryShare(slices[0], in: []) == 0)
    }

    @Test func chartsPaceVisibilityAndHistoricalUtilization() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        let start = try #require(calendar.date(from: DateComponents(year: 2026, month: 3, day: 1)))
        let end = start.addingTimeInterval(10 * 86400)
        let store = MoneyStore(snapshot: MoneyStore.sample().snapshot, now: start, calendar: calendar)
        func money(_ units: Int) -> Money { Money(minorUnits: units, currencyCode: "GBP") }
        store.plan = SpendingPlan(limit: money(10000), start: start, end: end)
        store.plan.setAside = 1000
        store.bills = []
        store.payments = [Payment(amount: money(300), category: .groceries, cardID: UUID(), date: start)]
        store.now = start.addingTimeInterval(86400)
        #expect(ChartsModel(store: store).paceRemaining == nil)
        store.now = start.addingTimeInterval(2 * 86400)
        #expect(ChartsModel(store: store).paceRemaining == 8000)
        let prior = ChartsModel.interval(offset: -1, plan: store.plan, calendar: calendar)
        store.archivedCycles = []
        #expect(ChartsModel(store: store, offset: -1).utilization == nil)
        store.archivedCycles = [CycleSummary(start: prior.start, end: prior.end, limit: money(5000), spent: money(700), billsPaid: 0, billsDue: 0)]
        store.payments.append(Payment(amount: money(700), category: .bills, cardID: UUID(), date: prior.start))
        let historical = ChartsModel(store: store, offset: -1)
        #expect(historical.utilization?.spent == 700)
        #expect(historical.utilization?.reserved == 0)
        #expect(historical.utilization?.remaining == 4300)
        #expect(historical.paceRemaining == nil)
        #expect(ChartsModel(store: store, customRange: HistoryDateRange(start: start, end: store.now)).paceRemaining == nil)
        store.payments.append(Payment(amount: Money(minorUnits: 500, currencyCode: "USD"), planAmount: money(0), category: .other, cardID: UUID(), date: store.now))
        #expect(ChartsModel(store: store).unvaluedCount == 1)
        #expect(ChartsModel(store: store).paceRemaining == nil)
    }

    @Test func cardCycleFlowsUseNativeAmountsAndExcludeMoves() {
        let store = MoneyStore.sample()
        let gbp = Card(name: "GBP", currencyCode: "GBP", tint: .violet, openingBalance: 0)
        let other = Card(name: "Other", currencyCode: "GBP", tint: .violet, openingBalance: 0)
        let usd = Card(name: "USD", currencyCode: "USD", tint: .violet, openingBalance: 0)
        store.cards = [gbp, other, usd]
        let date = store.plan.start
        func money(_ n: Int, _ code: String = "GBP") -> Money { Money(minorUnits: n, currencyCode: code) }
        store.payments = [
            Payment(kind: .move, amount: money(500), category: .other, cardID: gbp.id, date: date, destinationCardID: other.id, destinationAmount: money(500)),
            Payment(kind: .move, amount: money(500), category: .other, cardID: gbp.id, date: date, destinationCardID: usd.id, destinationAmount: money(650, "USD")),
            Payment(kind: .moneyIn, amount: money(100), category: .refund, cardID: gbp.id, date: date),
            Payment(amount: money(200), category: .bills, cardID: gbp.id, date: date, billID: UUID()),
            Payment(amount: money(350, "USD"), planAmount: money(250), category: .groceries, cardID: usd.id, date: date),
            Payment(amount: money(900), category: .other, cardID: gbp.id, date: store.plan.end),
            Payment(amount: money(900), category: .other, cardID: gbp.id, date: date.addingTimeInterval(-1))
        ]
        #expect(store.cardCycleFlows[gbp.id] == CardCycleFlow(income: 100, expenses: 200))
        #expect(store.cardCycleFlows[other.id] == CardCycleFlow())
        #expect(store.cardCycleFlows[usd.id] == CardCycleFlow(income: 0, expenses: 350))
    }

    @Test func cardCycleFlowsInvalidateOnPaymentMutationsAndCycleChange() throws {
        let store = MoneyStore.sample()
        let card = try #require(store.cards.first)
        store.payments = []
        let date = store.plan.start
        var payment = Payment(amount: Money(minorUnits: 100, currencyCode: card.currencyCode), category: .groceries, cardID: card.id, date: date)
        #expect(store.cardCycleFlows[card.id] == CardCycleFlow())
        #expect(store.save(payment))
        #expect(store.cardCycleFlows[card.id]?.expenses == 100)
        payment.amount = Money(minorUnits: 200, currencyCode: card.currencyCode)
        #expect(store.save(payment))
        #expect(store.cardCycleFlows[card.id]?.expenses == 200)
        store.delete(payment)
        #expect(store.cardCycleFlows[card.id]?.expenses == 0)
        store.undoLastChange()
        #expect(store.cardCycleFlows[card.id]?.expenses == 200)
        store.plan.start = date.addingTimeInterval(1)
        #expect(store.cardCycleFlows[card.id]?.expenses == 0)
    }

    @Test func dateRangeConfirmationLabelsUseActualPaydayCycle() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        let start = try #require(calendar.date(from: DateComponents(year: 2026, month: 3, day: 1)))
        let today = start.addingTimeInterval(14 * 86400)
        let plan = SpendingPlan(limit: Money(minorUnits: 1000, currencyCode: "GBP"), start: start.addingTimeInterval(4 * 86400), end: start.addingTimeInterval(30 * 86400))
        let cycle = HistoryDateRange.currentCycle(plan: plan, today: today, calendar: calendar)
        let locale = Locale(identifier: "en_US")
        func label(_ range: HistoryDateRange?) -> String {
            HistoryDateRange.confirmationLabel(for: range, cycle: cycle, today: today, calendar: calendar, locale: locale)
        }
        #expect(cycle.start == plan.start)
        #expect(cycle.end == today)
        #expect(label(cycle) == "Apply: This cycle")
        #expect(label(HistoryDateRange.Preset.last7Days.range(today: today, calendar: calendar)) == "Apply: Last 7 days")
        #expect(label(HistoryDateRange(start: start, end: today)) == "Apply: This month")
        let custom = HistoryDateRange(start: start, end: today.addingTimeInterval(-86400))
        #expect(label(custom) == "Apply: " + custom.formatted(calendar: calendar, now: today, locale: locale))
        #expect(label(nil) == "Apply: All dates")
    }

    @Test func rejectedRevealDoesNotCommit() throws {
        let model = OnboardingModel()
        let store = MoneyStore.sample()
        let before = store.snapshot
        let start = ContinuousClock.now
        #expect(model.next(at: start))
        model.balance = AmountInput(money: model.money(100_000))
        #expect(model.next(at: start + .seconds(1)))
        #expect(model.next(at: start + .seconds(2)))
        #expect(model.next(at: start + .seconds(3)))
        #expect(model.step == .reveal)
        #expect(!model.finishReveal(in: store, at: start + .seconds(3)))
        #expect(model.step == .reveal)
        #expect(store.snapshot.cards == before.cards)
        #expect(store.snapshot.payments == before.payments)
        #expect(model.finishReveal(in: store, at: start + .seconds(4)))
        #expect(model.step == .firstPayment)
        let card = try #require(store.cards.first)
        let payment = Payment(amount: model.money(100), category: .groceries, cardID: card.id, date: model.now)
        #expect(store.save(payment))
        #expect(!model.finishReveal(in: store, at: start + .seconds(5)))
        #expect(store.payments.contains { $0.id == payment.id })
    }

    @Test func staleReminderVisitCannotAdvance() {
        let model = OnboardingModel()
        let start = ContinuousClock.now
        #expect(model.next(at: start))
        model.balance = AmountInput(money: model.money(100_000))
        for index in 1...5 {
            #expect(model.next(at: start + .seconds(index)))
        }
        #expect(model.step == .reminders)
        let oldVisit = model.visitID
        model.back(at: start + .seconds(6))
        #expect(model.step == .firstPayment)
        #expect(model.next(at: start + .seconds(7)))
        #expect(model.step == .reminders)
        #expect(model.visitID != oldVisit)
        #expect(!model.completeReminderRequest(visit: oldVisit, at: start + .seconds(8)))
        #expect(model.step == .reminders)
        #expect(model.completeReminderRequest(visit: model.visitID, at: start + .seconds(8)))
        #expect(model.step == .trial)
    }

    @Test func transferSourceCannotRemainItsOwnDestination() {
        let model = AddPaymentModel(editing: nil, currencyCode: "GBP")
        let a = UUID()
        let b = UUID()
        model.kind = .move
        model.cardID = a
        model.destinationCardID = b
        model.receivedMajor = 20
        model.cardID = b
        #expect(model.destinationCardID == nil)
        #expect(model.receivedMajor == nil)
    }

    @Test func chartsClearSelectionWhenCategoryIsAbsent() {
        let slices = [ChartsModel.Slice(category: .groceries, total: 100)]
        #expect(ChartsModel.validSelection(.groceries, in: slices) == .groceries)
        #expect(ChartsModel.validSelection(.groceries, in: []) == nil)
        #expect(ChartsModel.validSelection(.other, in: slices) == nil)
        var selection = ChartsModel.validSelection(.groceries, in: slices)
        selection = ChartsModel.validSelection(selection, in: [])
        selection = ChartsModel.validSelection(selection, in: [.init(category: .transport, total: 50)])
        #expect(selection == nil)
    }

    @Test func longDateConfirmationUsesConciseLabel() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        let start = try #require(calendar.date(from: DateComponents(year: 2024, month: 12, day: 10)))
        let end = try #require(calendar.date(from: DateComponents(year: 2025, month: 11, day: 25)))
        let today = try #require(calendar.date(from: DateComponents(year: 2026, month: 3, day: 15)))
        let range = HistoryDateRange(start: start, end: end)
        let locale = Locale(identifier: "en_US")
        let full = HistoryDateRange.confirmationLabel(for: range, cycle: nil, today: today, calendar: calendar, locale: locale)
        let compact = HistoryDateRange.compactConfirmationLabel(for: range, cycle: nil, today: today, calendar: calendar, locale: locale)
        #expect(full.contains("2024"))
        #expect(full.contains("2025"))
        #expect(compact == "Apply: Custom dates")
        #expect(compact.count <= 24)
        let lastWeek = HistoryDateRange.Preset.last7Days.range(today: today, calendar: calendar)
        #expect(HistoryDateRange.compactConfirmationLabel(for: lastWeek, cycle: nil, today: today, calendar: calendar, locale: locale) == "Apply: Last 7 days")
    }

    @Test func sharedDeletionRespectsJoinBoundary() {
        let joined = Date(timeIntervalSince1970: 1_800_000_000)
        let amount = Money(minorUnits: 100, currencyCode: "GBP")
        let card = UUID()
        let privatePayment = Payment(amount: amount, category: .groceries, cardID: card, date: joined.addingTimeInterval(-1))
        let historical = Payment(amount: amount, category: .groceries, cardID: card, date: joined.addingTimeInterval(1))
        #expect(SharedPlanService.removedPaymentIDs(uploaded: [privatePayment.id, historical.id], payments: [privatePayment, historical], joinedOn: joined) == [privatePayment.id])
    }

    @Test func blockedStoreRejectsShareBeforeCloudKit() async {
        let store = MoneyStore(snapshot: MoneyStore.sample().snapshot, loadFailure: .init(reason: "Protected data unavailable", keptAs: nil))
        #expect(store.isWriteBlocked)
        var attempted = false
        await store.acceptShare(ownerName: "Owner") { attempted = true }
        #expect(!attempted)
        #expect(store.sharedWelcome == nil)
    }

    @Test func widgetLinkPopsTodayDestination() throws {
        let router = AppRouter()
        router.presentSettings()
        router.open(try #require(URL(string: "moneyapp://today")), isReady: true)
        #expect(router.todayDestination == nil)
        #expect(router.selectedTab == .today)
        #expect(router.sheet == nil)
    }
}
