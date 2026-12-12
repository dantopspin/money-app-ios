import Foundation
import Testing
import UIKit
@testable import MoneyApp

@MainActor
struct ArchitectureAuditRegressionTests {
    private let calendar: Calendar = {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(secondsFromGMT: 0) ?? .current
        return cal
    }()

    private func makeDate(year: Int, month: Int, day: Int, hour: Int = 12) -> Date {
        calendar.date(from: DateComponents(year: year, month: month, day: day, hour: hour)) ?? .now
    }

    private func makeSampleImageData() throws -> Data {
        let renderer = UIGraphicsImageRenderer(size: CGSize(width: 40, height: 40))
        let image = renderer.image { ctx in
            UIColor.systemIndigo.setFill()
            ctx.fill(CGRect(x: 0, y: 0, width: 40, height: 40))
        }
        return try #require(image.pngData())
    }

    @Test func widgetPresetTitleSurvivesLanguageSwitchWithoutAcceptingEditedNotes() {
        let store = MoneyStore.sample()
        let preset = FavoritePayment(note: "", amount: Money(minorUnits: 500, currencyCode: store.currencyCode), category: .groceries)
        for language in ["en", "ru", "kk"] {
            let title = store.categoryName(.groceries, locale: Locale(identifier: language))
            #expect(store.widgetRequestTitleMatches(title, preset: preset))
        }
        #expect(!store.widgetRequestTitleMatches("Unrelated stale title", preset: preset))
        let named = FavoritePayment(note: "Coffee", amount: preset.amount, category: .groceries)
        #expect(store.widgetRequestTitleMatches("Coffee", preset: named))
        #expect(!store.widgetRequestTitleMatches("Old coffee", preset: named))
        #expect(!store.widgetRequestTitleMatches(store.categoryName(.groceries, locale: Locale(identifier: "ru")), preset: named))
    }

    // MARK: - C1: Archived spendable cards excluded from CycleRoller & allowance

    @Test("C1: Archiving a spendable card excludes its balance from cycleOpeningCash, limit, and rollover")
    func c1ArchivingSpendableCardExcludesFromBudgetAndRollover() {
        let start = makeDate(year: 2026, month: 3, day: 1, hour: 0)
        let now = makeDate(year: 2026, month: 3, day: 5)
        let end = makeDate(year: 2026, month: 4, day: 1, hour: 0)
        let cardA = Card(name: "Main", currencyCode: "GBP", tint: .violet, openingBalance: 100_000, isSpendable: true)
        let cardB = Card(name: "Daily", currencyCode: "GBP", tint: .mint, openingBalance: 50_000, isSpendable: true)
        let plan = SpendingPlan(
            limit: Money(minorUnits: 150_000, currencyCode: "GBP"),
            start: start,
            end: end,
            rhythm: .monthly,
            cycleOpeningCash: 150_000
        )
        let store = MoneyStore(
            snapshot: MoneySnapshot(cards: [cardA, cardB], payments: [], bills: [], plan: plan, checkItems: []),
            now: now,
            calendar: calendar
        )

        #expect(store.plan.cycleOpeningCash == 150_000)
        #expect(store.plan.limit.minorUnits == 150_000)
        #expect(store.spendableCash.minorUnits == 150_000)

        #expect(store.archiveCard(id: cardA.id))
        #expect(store.plan.cycleOpeningCash == 50_000)
        #expect(store.plan.limit.minorUnits == 50_000)
        #expect(store.spendableCash.minorUnits == 50_000)

        // Advance past payday and verify rollover also excludes the archived card.
        store.now = makeDate(year: 2026, month: 4, day: 2)
        #expect(store.rollCyclesIfNeeded())
        #expect(store.plan.cycleOpeningCash == 50_000)
        #expect(store.plan.limit.minorUnits == 50_000)

        // Restore card and verify £1,500 returns.
        #expect(store.restoreCard(id: cardA.id))
        #expect(store.plan.cycleOpeningCash == 150_000)
        #expect(store.plan.limit.minorUnits == 150_000)
    }

    // MARK: - C2: Pre-cycle mutations refresh cycleOpeningCash & clamp setAside

    @Test("C2: Backdated payment, CSV import, and pre-rollover widget drain refresh cycleOpeningCash")
    func c2PreCycleMutationsRefreshOpeningCash() throws {
        let start = makeDate(year: 2026, month: 3, day: 10, hour: 0)
        let now = makeDate(year: 2026, month: 3, day: 12)
        let end = makeDate(year: 2026, month: 4, day: 10, hour: 0)
        let beforeCycle = makeDate(year: 2026, month: 3, day: 8)
        let card = Card(name: "Main", currencyCode: "GBP", tint: .violet, openingBalance: 100_000, isSpendable: true)
        let preset = FavoritePayment(note: "Coffee", amount: Money(minorUnits: 5_000, currencyCode: "GBP"), category: .eatingOut)
        let plan = SpendingPlan(
            limit: Money(minorUnits: 100_000, currencyCode: "GBP"),
            start: start,
            end: end,
            rhythm: .monthly,
            cycleOpeningCash: 100_000
        )
        let store = MoneyStore(
            snapshot: MoneySnapshot(
                cards: [card],
                payments: [],
                bills: [],
                plan: plan,
                checkItems: [],
                favoritePayments: [preset]
            ),
            now: now,
            calendar: calendar
        )

        // 1. Backdated payment
        let backdated = Payment(amount: Money(minorUnits: 20_000, currencyCode: "GBP"), category: .groceries, cardID: card.id, note: "Old shop", date: beforeCycle)
        #expect(store.save(backdated))
        #expect(store.plan.cycleOpeningCash == 80_000)
        #expect(store.plan.limit.minorUnits == 80_000)

        // 2. CSV import dated before cycle start
        let row = ImportedRow(date: beforeCycle, minorUnits: 15_000, isMoneyIn: false, note: "Statement item", category: .other)
        #expect(store.importPayments([row], into: card.id) == 1)
        #expect(store.plan.cycleOpeningCash == 65_000)
        #expect(store.plan.limit.minorUnits == 65_000)

        // 3. Pre-rollover widget quick-add drained after cycle start
        let queueDir = FileManager.default.temporaryDirectory.appending(path: "audit-c2-queue-\(UUID().uuidString)", directoryHint: .isDirectory)
        defer { try? FileManager.default.removeItem(at: queueDir) }
        PendingWidgetQuickAdd.enqueue(
            PendingWidgetQuickAdd(
                id: UUID(),
                presetID: preset.id,
                title: preset.note,
                amountMinorUnits: preset.amount.minorUnits,
                currencyCode: preset.amount.currencyCode,
                categoryRaw: preset.category.rawValue,
                requestedAt: beforeCycle
            ),
            in: queueDir
        )
        let drained = store.drainPendingWidgetQuickAdds(in: queueDir, isBiometricLocked: false)
        #expect(drained == 1)
        #expect(store.plan.cycleOpeningCash == 60_000)
        #expect(store.plan.limit.minorUnits == 60_000)

        // 4. Deleting backdated payment restores opening cash
        store.delete(backdated, offersUndo: false)
        #expect(store.plan.cycleOpeningCash == 80_000)
        #expect(store.plan.limit.minorUnits == 80_000)
    }

    @Test("C2: Deleting in-cycle income clamps setAside so plan.spendable is never negative")
    func c2DeletingInCycleIncomeClampsSetAside() {
        let start = makeDate(year: 2026, month: 3, day: 1, hour: 0)
        let now = makeDate(year: 2026, month: 3, day: 5)
        let end = makeDate(year: 2026, month: 4, day: 1, hour: 0)
        let card = Card(name: "Main", currencyCode: "GBP", tint: .violet, openingBalance: 50_000, isSpendable: true)
        let income = Payment(kind: .moneyIn, amount: Money(minorUnits: 50_000, currencyCode: "GBP"), category: .income, cardID: card.id, note: "Bonus", date: now)
        var plan = SpendingPlan(
            limit: Money(minorUnits: 100_000, currencyCode: "GBP"),
            start: start,
            end: end,
            rhythm: .monthly,
            cycleOpeningCash: 50_000
        )
        plan.setAside = 80_000
        let store = MoneyStore(
            snapshot: MoneySnapshot(cards: [card], payments: [income], bills: [], plan: plan, checkItems: []),
            now: now,
            calendar: calendar
        )

        #expect(store.plan.spendable == 20_000)
        store.delete(income, offersUndo: false)
        #expect(store.plan.limit.minorUnits == 50_000)
        #expect((store.plan.setAside ?? 0) <= store.plan.limit.minorUnits)
        #expect(store.plan.spendable >= 0)
    }

    // MARK: - C3 & H11: Attachment orphan pruning & undo window safety

    @Test("C3 & H11: Prune keeps live & undo-window attachments and deletes orphans after undo clears")
    func c3AndH11AttachmentPruneRespectsLiveAndUndoWindow() throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "audit-attach-\(UUID().uuidString)", directoryHint: .isDirectory)
        defer { try? FileManager.default.removeItem(at: folder) }
        let data = try makeSampleImageData()

        let liveFile = try AttachmentStore.saveImageData(data, in: folder)
        let deletedFile = try AttachmentStore.saveImageData(data, in: folder)
        let orphanFile = try AttachmentStore.saveImageData(data, in: folder)

        let card = Card(name: "Main", currencyCode: "GBP", tint: .violet, openingBalance: 50_000)
        let now = makeDate(year: 2026, month: 3, day: 10)
        var livePayment = Payment(amount: Money(minorUnits: 1_000, currencyCode: "GBP"), category: .groceries, cardID: card.id, note: "Live", date: now)
        livePayment.attachmentFilename = liveFile
        var deletedPayment = Payment(amount: Money(minorUnits: 2_000, currencyCode: "GBP"), category: .groceries, cardID: card.id, note: "Del", date: now)
        deletedPayment.attachmentFilename = deletedFile

        let plan = SpendingPlan(limit: Money(minorUnits: 50_000, currencyCode: "GBP"), start: now, end: makeDate(year: 2026, month: 4, day: 10))
        let store = MoneyStore(
            snapshot: MoneySnapshot(cards: [card], payments: [livePayment, deletedPayment], bills: [], plan: plan, checkItems: []),
            now: now,
            calendar: calendar
        )

        store.delete(deletedPayment, offersUndo: true)
        store.pruneOrphanedAttachments(in: folder)
        // Live and undo-window files survive; true orphan is removed.
        #expect(AttachmentStore.loadData(filename: liveFile, in: folder) != nil)
        #expect(AttachmentStore.loadData(filename: deletedFile, in: folder) != nil)
        #expect(AttachmentStore.loadData(filename: orphanFile, in: folder) == nil)

        // Once undo clears, the deleted payment's file is pruned while the live file stays.
        store.clearUndo()
        store.pruneOrphanedAttachments(in: folder)
        #expect(AttachmentStore.loadData(filename: liveFile, in: folder) != nil)
        #expect(AttachmentStore.loadData(filename: deletedFile, in: folder) == nil)
    }

    // MARK: - C4: deleteCard invariants, cleanup, and durable rollback

    @Test("C4: deleteCard refuses last active card when archived card exists")
    func c4DeleteCardRefusesLastActiveCard() {
        let active = Card(name: "Active", currencyCode: "GBP", tint: .violet, openingBalance: 50_000)
        let archived = Card(name: "Old", currencyCode: "GBP", tint: .ocean, openingBalance: 10_000, isArchived: true)
        let now = makeDate(year: 2026, month: 3, day: 10)
        let plan = SpendingPlan(limit: Money(minorUnits: 50_000, currencyCode: "GBP"), start: now, end: makeDate(year: 2026, month: 4, day: 10))
        let store = MoneyStore(
            snapshot: MoneySnapshot(cards: [active, archived], payments: [], bills: [], plan: plan, checkItems: []),
            now: now,
            calendar: calendar
        )

        #expect(!store.canDeleteCard(id: active.id))
        #expect(!store.deleteCard(id: active.id))
        #expect(store.activeCards.count == 1)
        #expect(store.canDeleteCard(id: archived.id))
    }

    @Test("C4: deleteCard cleans up linked goals, recurring incomes, trip payment IDs, and rolls back on disk failure")
    func c4DeleteCardCleanupAndRollback() {
        let cardA = Card(name: "Main", currencyCode: "GBP", tint: .violet, openingBalance: 50_000, isSpendable: true)
        let cardB = Card(name: "Savings", currencyCode: "GBP", tint: .mint, openingBalance: 30_000, isSpendable: false)
        let now = makeDate(year: 2026, month: 3, day: 10)
        let paymentB = Payment(amount: Money(minorUnits: 1_000, currencyCode: "GBP"), category: .other, cardID: cardB.id, note: "Trip", date: now)
        let goal = SavingsGoal(cardID: cardB.id, name: "Holiday", target: Money(minorUnits: 100_000, currencyCode: "GBP"))
        let recurring = RecurringIncome(name: "Interest", amount: Money(minorUnits: 2_000, currencyCode: "GBP"), cardID: cardB.id, category: .income, repeats: .monthly, nextExpectedDate: now)
        let trip = TripBudget(name: "Lisbon", limit: Money(minorUnits: 50_000, currencyCode: "GBP"), paymentIDs: [paymentB.id])
        let plan = SpendingPlan(limit: Money(minorUnits: 50_000, currencyCode: "GBP"), start: now, end: makeDate(year: 2026, month: 4, day: 10))
        let snapshot = MoneySnapshot(
            cards: [cardA, cardB],
            payments: [paymentB],
            bills: [],
            plan: plan,
            checkItems: [],
            savingsGoals: [goal],
            recurringIncomes: [recurring],
            tripBudgets: [trip]
        )

        // 1. Failing writer rolls back completely
        let failingStore = MoneyStore(
            snapshot: snapshot,
            now: now,
            calendar: calendar,
            writer: SnapshotWriter(save: { _ in throw CocoaError(.fileWriteNoPermission) })
        )
        #expect(!failingStore.deleteCard(id: cardB.id))
        #expect(failingStore.cards.count == 2)
        #expect(failingStore.savingsGoals.count == 1)
        #expect(failingStore.recurringIncomes.count == 1)
        #expect(failingStore.tripBudgets[0].paymentIDs == [paymentB.id])

        // 2. Successful delete cleans up all linked records
        let okStore = MoneyStore(snapshot: snapshot, now: now, calendar: calendar)
        #expect(okStore.deleteCard(id: cardB.id))
        #expect(okStore.cards.map(\.id) == [cardA.id])
        #expect(okStore.savingsGoals.isEmpty)
        #expect(okStore.recurringIncomes.isEmpty)
        #expect(okStore.tripBudgets[0].paymentIDs.isEmpty)
    }

    // MARK: - C5: WidgetSnapshot reflects AppLock immediately

    @Test("C5: WidgetSnapshot captures biometric lock state immediately without ledger mutation")
    func c5WidgetSnapshotReflectsBiometricLock() throws {
        let now = makeDate(year: 2026, month: 3, day: 10)
        let card = Card(name: "Main", currencyCode: "GBP", tint: .violet, openingBalance: 50_000)
        let plan = SpendingPlan(limit: Money(minorUnits: 50_000, currencyCode: "GBP"), start: now, end: makeDate(year: 2026, month: 4, day: 10))
        let store = MoneyStore(
            snapshot: MoneySnapshot(cards: [card], payments: [], bills: [], plan: plan, checkItems: []),
            now: now,
            calendar: calendar
        )

        let priorKey = UserDefaults.standard.object(forKey: AppLock.storageKey)
        defer {
            if let priorKey {
                UserDefaults.standard.set(priorKey, forKey: AppLock.storageKey)
            } else {
                UserDefaults.standard.removeObject(forKey: AppLock.storageKey)
            }
        }

        UserDefaults.standard.set(true, forKey: AppLock.storageKey)
        #expect(store.widgetSnapshot.isBiometricLockEnabled == true)

        UserDefaults.standard.set(false, forKey: AppLock.storageKey)
        #expect(store.widgetSnapshot.isBiometricLockEnabled == false)
    }

    // MARK: - H1: PersonalSyncCodec preserves merchantRules & tripBudgets

    @Test("H1: PersonalSyncCodec round-trip preserves merchantRules and tripBudgets")
    func h1PersonalSyncCodecPreservesMerchantRulesAndTripBudgets() throws {
        let now = makeDate(year: 2026, month: 3, day: 10)
        let card = Card(name: "Main", currencyCode: "GBP", tint: .violet, openingBalance: 50_000)
        let payment = Payment(amount: Money(minorUnits: 2_500, currencyCode: "GBP"), category: .eatingOut, cardID: card.id, note: "Pret", date: now)
        let rule = MerchantRule(merchant: "Pret", kind: .moneyOut, category: .eatingOut)
        let trip = TripBudget(name: "Paris", limit: Money(minorUnits: 40_000, currencyCode: "GBP"), paymentIDs: [payment.id])
        let plan = SpendingPlan(limit: Money(minorUnits: 50_000, currencyCode: "GBP"), start: now, end: makeDate(year: 2026, month: 4, day: 10))
        let snapshot = MoneySnapshot(
            cards: [card],
            payments: [payment],
            bills: [],
            plan: plan,
            checkItems: [],
            merchantRules: [rule],
            tripBudgets: [trip]
        )

        let records = try PersonalSyncCodec.records(from: snapshot, timestamps: [:], now: now)
        let restored = try #require(PersonalSyncCodec.snapshot(from: records, preservingCheckItems: []))
        #expect(restored.merchantRules == [rule])
        #expect(restored.tripBudgets == [trip])
    }

    // MARK: - H2: Archived & goal-linked card invariants

    @Test("H2: New payments, saveGoal, and moveGoalMoney reject archived cards; setSpendable protects goal cards")
    func h2ArchivedAndGoalLinkedCardInvariants() {
        let now = makeDate(year: 2026, month: 3, day: 10)
        let activeSpend = Card(name: "Spend", currencyCode: "GBP", tint: .violet, openingBalance: 50_000, isSpendable: true)
        let archivedSpend = Card(name: "Archived", currencyCode: "GBP", tint: .ocean, openingBalance: 50_000, isSpendable: true, isArchived: true)
        let archivedSavings = Card(name: "Old Savings", currencyCode: "GBP", tint: .mint, openingBalance: 20_000, isSpendable: false, isArchived: true)
        let activeSavings = Card(name: "Goal Savings", currencyCode: "GBP", tint: .mint, openingBalance: 20_000, isSpendable: false)
        let existingHistorical = Payment(amount: Money(minorUnits: 1_000, currencyCode: "GBP"), category: .groceries, cardID: archivedSpend.id, note: "Past", date: now)
        let goal = SavingsGoal(cardID: activeSavings.id, name: "Emergency", target: Money(minorUnits: 100_000, currencyCode: "GBP"))
        let plan = SpendingPlan(limit: Money(minorUnits: 50_000, currencyCode: "GBP"), start: now, end: makeDate(year: 2026, month: 4, day: 10))

        let store = MoneyStore(
            snapshot: MoneySnapshot(
                cards: [activeSpend, archivedSpend, archivedSavings, activeSavings],
                payments: [existingHistorical],
                bills: [],
                plan: plan,
                checkItems: [],
                savingsGoals: [goal]
            ),
            now: now,
            calendar: calendar
        )

        // New payment on archived card rejected
        let newOnArchived = Payment(amount: Money(minorUnits: 500, currencyCode: "GBP"), category: .groceries, cardID: archivedSpend.id, note: "New", date: now)
        #expect(!store.save(newOnArchived))

        // Editing existing historical payment on archived card still succeeds
        var editedHistorical = existingHistorical
        editedHistorical.note = "Updated note"
        #expect(store.save(editedHistorical))

        // saveGoal on archived tracked card rejected
        let badGoal = SavingsGoal(cardID: archivedSavings.id, name: "Bad", target: Money(minorUnits: 50_000, currencyCode: "GBP"))
        #expect(!store.saveGoal(badGoal))

        // moveGoalMoney using archived spendable card rejected
        #expect(!store.moveGoalMoney(goalID: goal.id, otherCardID: archivedSpend.id, amount: Money(minorUnits: 5_000, currencyCode: "GBP"), withdrawing: false))

        // setSpendable(true) on goal-linked tracked card rejected
        store.setSpendable(true, forCardID: activeSavings.id)
        #expect(store.card(id: activeSavings.id)?.isSpendable == false)
    }

    // MARK: - H3: deleteCategory & start(with:) handle recurringIncomes

    @Test("H3: deleteCategory reassigns recurringIncomes and start(with:) clears recurringIncomes")
    func h3RecurringIncomeCategoryReassignmentAndStartReset() throws {
        let now = makeDate(year: 2026, month: 3, day: 10)
        let card = Card(name: "Main", currencyCode: "GBP", tint: .violet, openingBalance: 50_000)
        let plan = SpendingPlan(limit: Money(minorUnits: 50_000, currencyCode: "GBP"), start: now, end: makeDate(year: 2026, month: 4, day: 10))
        let store = MoneyStore(
            snapshot: MoneySnapshot(cards: [card], payments: [], bills: [], plan: plan, checkItems: []),
            now: now,
            calendar: calendar
        )

        let custom = try store.addCategory(name: "Consulting", symbol: "briefcase", tint: .ink, isIncome: true)
        let income = RecurringIncome(
            name: "Retainer",
            amount: Money(minorUnits: 100_000, currencyCode: "GBP"),
            cardID: card.id,
            category: custom.category,
            repeats: .monthly,
            nextExpectedDate: now
        )
        #expect(store.saveRecurringIncome(income))

        try store.deleteCategory(id: custom.id, replacement: .income)
        #expect(store.recurringIncomes.first?.category == .income)

        let freshCard = Card(name: "Fresh", currencyCode: "GBP", tint: .violet, openingBalance: 20_000)
        store.start(with: plan, bills: [], card: freshCard)
        #expect(store.recurringIncomes.isEmpty)
    }

    // MARK: - H4 & H5: Serialized & cached historical exchange rates

    @Test("H4 & H5: Concurrent saveHistoricalTable calls preserve every date without clobbering")
    func h4AndH5ConcurrentHistoricalRateSavesAreSerialized() async {
        let tempURL = FileManager.default.temporaryDirectory.appending(path: "audit-rates-\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: tempURL) }

        let baseDate = makeDate(year: 2026, month: 1, day: 1)
        let cal = calendar

        await withTaskGroup(of: Void.self) { group in
            for offset in 0..<20 {
                let date = cal.date(byAdding: .day, value: offset, to: baseDate) ?? baseDate
                let rateValue = Decimal(string: "0.\(80 + offset)") ?? Decimal(1)
                let table = RateTable(base: "USD", rates: ["USD": 1, "GBP": rateValue], updatedAt: date)
                group.addTask {
                    ExchangeRateService.saveHistoricalTable(table, for: date, calendar: cal, to: tempURL)
                }
            }
        }

        let loaded = ExchangeRateService.loadHistoricalCache(from: tempURL)
        #expect(loaded.count == 20)

        // Repeated cached lookups return exact values
        for offset in 0..<20 {
            let date = cal.date(byAdding: .day, value: offset, to: baseDate) ?? baseDate
            let expected = Decimal(string: "0.\(80 + offset)") ?? Decimal(1)
            let actual = ExchangeRateService.cachedHistoricalRate(for: date, from: "USD", to: "GBP", calendar: cal, cacheURL: tempURL)
            #expect(actual == expected)
        }
    }

    // MARK: - H8: ImportPhase explicit state machine

    @Test("H8: ImportPhase transitions to failed on commit error instead of staying in preview")
    func h8ImportPhaseCommitErrorNeverShadowed() {
        let failed = ImportPhase.afterCommit(count: 0, expected: 3, hasSaveError: true)
        if case .failed = failed {
            #expect(failed.previewResult == nil)
            #expect(!failed.isImported)
        } else {
            Issue.record("Expected .failed phase when commit wrote 0 of 3 expected rows")
        }

        let succeeded = ImportPhase.afterCommit(count: 3, expected: 3, hasSaveError: false)
        #expect(succeeded.importedCount == 3)
        #expect(succeeded.isImported)
    }

    // MARK: - H9 & H10: Cached maxSetAside, category spent, and spendingAnomalies

    @Test("H9 & H10: Store caches maxSetAside, spent(on:), and spendingAnomalies and invalidates on mutation")
    func h9AndH10StoreCachesInvalidateCorrectly() {
        let start = makeDate(year: 2026, month: 3, day: 1, hour: 0)
        let now = makeDate(year: 2026, month: 3, day: 10)
        let end = makeDate(year: 2026, month: 4, day: 1, hour: 0)
        let card = Card(name: "Main", currencyCode: "GBP", tint: .violet, openingBalance: 100_000, isSpendable: true)
        let p1 = Payment(amount: Money(minorUnits: 10_000, currencyCode: "GBP"), category: .groceries, cardID: card.id, note: "Shop", date: now)
        let plan = SpendingPlan(limit: Money(minorUnits: 100_000, currencyCode: "GBP"), start: start, end: end, rhythm: .monthly, cycleOpeningCash: 100_000)

        let store = MoneyStore(
            snapshot: MoneySnapshot(cards: [card], payments: [p1], bills: [], plan: plan, checkItems: []),
            now: now,
            calendar: calendar
        )

        #expect(store.maxSetAside == 90_000)
        #expect(store.spent(on: .groceries) == 10_000)
        #expect(store.spent(on: .eatingOut) == 0)
        _ = store.spendingAnomalies

        let p2 = Payment(amount: Money(minorUnits: 5_000, currencyCode: "GBP"), category: .groceries, cardID: card.id, note: "More", date: now)
        #expect(store.save(p2))
        #expect(store.maxSetAside == 85_000)
        #expect(store.spent(on: .groceries) == 15_000)
    }

    // MARK: - H12: Async off-main-thread AttachmentStore helpers

    @Test("H12: AttachmentStore async save and load round-trip cleanly")
    func h12AttachmentStoreAsyncRoundTrip() async throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "audit-async-attach-\(UUID().uuidString)", directoryHint: .isDirectory)
        defer { try? FileManager.default.removeItem(at: folder) }
        let data = try makeSampleImageData()

        let filename = try await AttachmentStore.saveImageDataAsync(data, in: folder)
        let image = await AttachmentStore.loadImageAsync(filename: filename, in: folder)
        #expect(image != nil)
    }
}
