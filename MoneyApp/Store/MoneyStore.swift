import Foundation
import Observation

/// The single source of truth for money data. Views read it from the environment.
@MainActor
@Observable
final class MoneyStore {
    var cards: [Card] { didSet { revision &+= 1 } }
    var payments: [Payment] { didSet { revision &+= 1 } }
    var bills: [Bill] { didSet { revision &+= 1 } }
    var plan: SpendingPlan { didSet { revision &+= 1 } }
    var checkItems: [CheckItem]
    var debts: [Debt]
    var things: [OwnedThing]
    /// Pay cycles that have closed, oldest first.
    var archivedCycles: [CycleSummary] { didSet { revision &+= 1 } }
    /// A cycle closed and nobody has seen how it went yet. Today shows it once.
    var unseenCycleSummary: CycleSummary?
    /// The card bills and caught payments come out of.
    var defaultCardID: Card.ID? { didSet { revision &+= 1 } }
    /// Today's exchange rates (cached on disk; refreshed when the app opens).
    var rates: RateTable?

    /// Set when saved data was there and could not be read. The unreadable file is
    /// kept, never overwritten, and the app starts empty rather than pretending.
    private(set) var loadFailure: LoadFailure?

    struct LoadFailure: Equatable, Sendable {
        var reason: String
        var keptAs: String?
        var needsNewerApp = false
    }

    /// Monotonic across all `MoneyStore` instances so queued writes never collide
    /// on `SnapshotWriter.shared`.
    private static var nextWriteSequence = 0
    @ObservationIgnored private var writeSequence = 0
    @ObservationIgnored private var pendingWrite: Task<Void, Never>?
    /// Set when the saved file cannot safely be overwritten (newer schema or an
    /// unreadable file that could not be moved aside).
    private(set) var isWriteBlocked = false

    /// The last save or delete, while its Undo is still offered.
    private(set) var lastChange: UndoableChange?
    /// Set when saving to disk fails, so the UI can say so.
    var saveError: String?

    /// Injected so previews and tests can pin "today".
    var now: Date { didSet { revision &+= 1 } }
    var calendar: Calendar { didSet { revision &+= 1 } }

    /// Bumped when anything the derived numbers read changes.
    @ObservationIgnored var revision = 0
    @ObservationIgnored var allowanceCache: (revision: Int, value: DailyAllowance)?
    @ObservationIgnored var forecastCache: (revision: Int, value: PaydayForecast)?
    @ObservationIgnored var balancesCache: (revision: Int, value: [Card.ID: Int])?
    @ObservationIgnored var searchIndexCache: (revision: Int, value: [IndexedPayment])?
    @ObservationIgnored var daySectionsCache: (key: DaySectionsKey, value: [DaySection])?
    @ObservationIgnored var suggestionsCache: (revision: Int, chosen: [HistoryToken], value: [HistoryToken])?
    @ObservationIgnored var dayTotalsCache: (revision: Int, value: [Date: Money])?
    /// The widget's last published data, so saving doesn't read the widget file back each time.
    @ObservationIgnored var lastWidgetSnapshot: WidgetSnapshot?

    @ObservationIgnored private var undoTask: Task<Void, Never>?
    /// Something the person asked for failed. Shown under Undo's place, then clears itself.
    private(set) var notice: StatusNotice?
    /// Set after joining someone's plan; RootView shows the welcome sheet once.
    var sharedWelcome: SharedPlanWelcome?
    @ObservationIgnored private var noticeTask: Task<Void, Never>?
    /// The shared plan, when there is one. Observable on its own.
    @ObservationIgnored let sharing: SharedPlanService

    init(snapshot: MoneySnapshot, now: Date = .now, calendar: Calendar = .current) {
        cards = snapshot.cards
        payments = snapshot.payments
        bills = snapshot.bills
        plan = snapshot.plan
        checkItems = snapshot.checkItems
        debts = snapshot.debts
        things = snapshot.things
        archivedCycles = snapshot.archivedCycles
        unseenCycleSummary = snapshot.unseenCycleSummary
        defaultCardID = snapshot.defaultCardID
        rates = ExchangeRateService.cached()
        sharing = SharedPlanService()
        self.now = now
        self.calendar = calendar
    }

    static let shared = MoneyStore.launch()

    static func launch(now: Date = .now, calendar: Calendar = .current) -> MoneyStore {
        switch MoneySnapshot.load() {
        case .loaded(let saved):
            return MoneyStore(snapshot: saved, now: now, calendar: calendar)
        case .empty:
            return sample(now: now, calendar: calendar)
        case .tooNew(let version):
            let currency = Locale.current.currency?.identifier ?? "USD"
            let store = MoneyStore(
                snapshot: .empty(currencyCode: currency, now: now, calendar: calendar),
                now: now,
                calendar: calendar
            )
            store.loadFailure = LoadFailure(
                reason: String(localized: "It was saved by a newer version of Money (file version \(version))."),
                keptAs: nil,
                needsNewerApp: true
            )
            store.isWriteBlocked = true
            UserDefaults.standard.set(false, forKey: "hasFinishedOnboarding")
            return store
        case .damaged(let reason, let keptAs):
            let currency = Locale.current.currency?.identifier ?? "USD"
            let store = MoneyStore(
                snapshot: .empty(currencyCode: currency, now: now, calendar: calendar),
                now: now,
                calendar: calendar
            )
            store.loadFailure = LoadFailure(reason: reason, keptAs: keptAs)
            // If the original file could not be moved aside (e.g. locked or I/O error),
            // keep writes blocked so it is never overwritten silently.
            store.isWriteBlocked = (keptAs == nil)
            UserDefaults.standard.set(false, forKey: "hasFinishedOnboarding")
            return store
        }
    }

    func clearLoadFailure() {
        loadFailure = nil
    }

    func startFresh() throws {
        try deleteAll()
        isWriteBlocked = false
    }

    // MARK: Setup & Reset

    /// Replaces everything with the plan built in onboarding.
    func start(with plan: SpendingPlan, bills: [Bill], card: Card) {
        var plan = plan
        if plan.cycleOpeningCash == nil {
            plan.cycleOpeningCash = card.isSpendable ? max(0, plan.limit.minorUnits) : 0
        }
        if plan.rhythm == nil {
            plan.rhythm = PayRhythm.inferred(fromDays: plan.days(calendar: calendar))
        }
        clearTransientState()
        self.plan = plan
        self.bills = bills
        cards = [card]
        defaultCardID = card.id
        payments = []
        checkItems = []
        debts = []
        things = []
        archivedCycles = []
        unseenCycleSummary = nil
        loadFailure = nil
        persist()
    }

    func loadSample() {
        let sample = MoneyStore.sampleSnapshot(now: now, calendar: calendar)
        clearTransientState()
        apply(sample)
        persist()
    }

    func deleteAll() throws {
        pendingWrite?.cancel()
        let sequence = allocateWriteSequence()
        try SnapshotWriter.deleteImmediately(sequence: sequence)
        clearTransientState()
        apply(.empty(currencyCode: currencyCode, now: now, calendar: calendar))
        loadFailure = nil
        isWriteBlocked = false
        UserDefaults.standard.set(false, forKey: "hasFinishedOnboarding")
    }

    // MARK: Notices & Undo Plumbing

    func post(_ notice: StatusNotice) {
        self.notice = notice
        noticeTask?.cancel()
        noticeTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(6))
            guard !Task.isCancelled else { return }
            self?.notice = nil
        }
    }

    func clearNotice() {
        noticeTask?.cancel()
        notice = nil
    }

    func offerUndo(_ change: UndoableChange) {
        lastChange = change
        undoTask?.cancel()
        undoTask = Task { [weak self] in
            try? await Task.sleep(for: Metrics.undoWindow)
            guard !Task.isCancelled else { return }
            self?.lastChange = nil
        }
    }

    func clearUndo() {
        undoTask?.cancel()
        lastChange = nil
    }

    func clearTransientState() {
        clearUndo()
        clearNotice()
    }

    // MARK: Persistence

    var snapshot: MoneySnapshot {
        MoneySnapshot(
            cards: cards,
            payments: payments,
            bills: bills,
            plan: plan,
            checkItems: checkItems,
            debts: debts,
            things: things,
            archivedCycles: archivedCycles,
            unseenCycleSummary: unseenCycleSummary,
            defaultCardID: defaultCardID
        )
    }

    /// Writes now, synchronously, coordinated with any in-flight background writes.
    func save() {
        persist()
        flush()
    }

    func persist(syncShared: Bool = true) {
        guard !isWriteBlocked else { return }
        syncDerivedLimit()
        enqueueWrite(syncShared: syncShared)
    }

    private func didPersist(syncShared: Bool = true) {
        publishWidgetSnapshot()
        if self === MoneyStore.shared {
            Task { await Reminders.reschedule(for: self) }
        }
        if syncShared, sharing.isActive {
            Task { await syncSharedPlan() }
        }
    }

    private func allocateWriteSequence() -> Int {
        Self.nextWriteSequence += 1
        writeSequence = Self.nextWriteSequence
        return writeSequence
    }

    private func enqueueWrite(syncShared: Bool) {
        let sequence = allocateWriteSequence()
        pendingWrite?.cancel()
        let value = snapshot
        pendingWrite = Task { @MainActor [weak self] in
            guard let self, !Task.isCancelled, sequence == self.writeSequence else { return }
            do {
                try await SnapshotWriter.shared.write(value, sequence: sequence)
                guard !Task.isCancelled, sequence == self.writeSequence else { return }
                self.saveError = nil
                self.didPersist(syncShared: syncShared)
            } catch {
                guard !Task.isCancelled, sequence == self.writeSequence else { return }
                self.saveError = error.localizedDescription
            }
        }
    }

    private func flush() {
        guard !isWriteBlocked else { return }
        pendingWrite?.cancel()
        let sequence = allocateWriteSequence()
        do {
            try SnapshotWriter.writeImmediately(snapshot, sequence: sequence)
            saveError = nil
            didPersist()
        } catch {
            saveError = error.localizedDescription
        }
    }

    private func apply(_ snapshot: MoneySnapshot) {
        cards = snapshot.cards
        payments = snapshot.payments
        bills = snapshot.bills
        plan = snapshot.plan
        checkItems = snapshot.checkItems
        debts = snapshot.debts
        things = snapshot.things
        archivedCycles = snapshot.archivedCycles
        unseenCycleSummary = snapshot.unseenCycleSummary
        defaultCardID = snapshot.defaultCardID
    }
}