import Foundation
import Observation

@MainActor
@Observable
final class OnboardingModel {
    private(set) var step: OnboardingStep = .welcome { didSet { if step != oldValue { visitID = UUID() } } }
    private(set) var visitID = UUID()
    /// Drives the push direction of the step transition.
    private(set) var isMovingBack = false

    // MARK: Card

    /// Card names for the phone's region, then Cash.
    private(set) var banks: [BankSuggestion]
    private let bankRegion: Locale.Region?
    private var pickedBank = false
    var cardName: String
    var cardTint: Card.Tint
    var balance: AmountInput
    var includePrimary = true
    var additional: [Card] = []
    var reserve = 0
    var spendableCash: Int {
        additional.filter(\.isSpendable).reduce(includePrimary ? balance.minorUnits : 0) {
            $0.addingClamped($1.openingBalance)
        }
    }
    var available: Int { spendableCash.subtractingClamped(reserve) }
    var shortfall: Int { max(0, billsTotal.subtractingClamped(available)) }
    var saveFailed = false
    private var completed = false
    private var monthlyAnchor: Int?
    var hasEnteredBalance: Bool { balance.text.contains(where: { $0.isNumber }) }

    /// Starts from the phone's region. Changing it clears the amounts typed in the old one.
    var currencyCode: String {
        didSet {
            guard currencyCode != oldValue else { return }
            balance = AmountInput(fractionDigits: CurrencyInfo.fractionDigits(for: currencyCode))
            bills.removeAll()
            additional.removeAll()
            reserve = 0
        }
    }
    /// Kept across going back, so the first payment stays on the same card.
    let cardID = UUID()

    // MARK: Payday

    /// Picking a rhythm suggests the next payday; the calendar can then change it.
    var rhythm: PayRhythm = .monthly {
        didSet {
            guard rhythm != oldValue else { return }
            monthlyAnchor = nil
            nextPayday = rhythm == .monthly
                ? rhythm.nextPayday(after: today, lastCycleDays: 30, calendar: calendar)
                : calendar.date(byAdding: .day, value: rhythm.defaultDaysToPayday, to: today) ?? nextPayday
        }
    }
    func chooseMonthlyDay(_ day: Int) {
        guard (1...31).contains(day), let month = calendar.dateInterval(of: .month, for: today) else { return }
        func boundary(_ start: Date) -> Date {
            let count = calendar.range(of: .day, in: .month, for: start)?.count ?? 28
            return calendar.date(byAdding: .day, value: min(day, count) - 1, to: start) ?? tomorrow
        }
        let candidate = boundary(month.start)
        nextPayday = candidate > today ? candidate : boundary(month.end)
        monthlyAnchor = day
    }

    var nextPayday: Date {
        didSet {
            monthlyAnchor = nil
            guard nextPayday < oldValue else { return }
            let last = lastDayBeforePayday
            for index in bills.indices where bills[index].dueDate > last {
                bills[index].dueDate = last
            }
            bills.sort { $0.dueDate < $1.dueDate }
        }
    }

    // MARK: Bills

    private(set) var bills: [BillDraft] = []

    // MARK: First payment and Pro

    private(set) var firstPayment: ExamplePayment?
    private(set) var spokenFirstPayments: [Payment] = []

    var hasFirstPayment: Bool { firstPayment != nil || !spokenFirstPayments.isEmpty }
    /// The plan picked on the Pro screen.
    var trialProductID = PurchaseManager.yearlyID
    /// True while a purchase sheet is up, so the button can't be double-tapped.
    var isPurchasing = false

    var now: Date
    let calendar: Calendar

    init(
        now: Date = .now,
        calendar: Calendar = .current,
        region: Locale.Region? = Locale.current.region,
        currencyCode: String = Locale.current.currency?.identifier ?? "USD"
    ) {
        self.now = now
        self.calendar = calendar
        self.currencyCode = currencyCode
        bankRegion = region
        let banks = BankSuggestion.suggestions(for: region)
        self.banks = banks
        cardName = banks.first?.name ?? AppLanguage.localized("Everyday")
        cardTint = banks.first?.tint ?? .violet
        balance = AmountInput(fractionDigits: CurrencyInfo.fractionDigits(for: currencyCode))
        let start = calendar.startOfDay(for: now)
        nextPayday = PayRhythm.monthly.nextPayday(after: start, lastCycleDays: 30, calendar: calendar)
        #if DEBUG
        // CI screenshots: -screenshotOnboardingStep trial opens on that step.
        if let name = UserDefaults.standard.string(forKey: "screenshotOnboardingStep"),
           let jump = OnboardingStep.allCases.first(where: { "\($0)" == name }) {
            step = jump
            // Steps after Card need a balance and bills to show anything real: without
            // them the reveal can only be photographed as "bills are more than your money".
            if jump > .card {
                let unit = minorUnitScale
                balance = AmountInput(money: money(1_240 * unit))
                for (preset, whole) in zip(presetsNotAdded, [550, 45]) {
                    var bill = draft(for: preset)
                    bill.amount = whole * unit
                    save(bill)
                }
            }
        }
        #endif
    }

    var today: Date { calendar.startOfDay(for: now) }

    var tomorrow: Date { calendar.date(byAdding: .day, value: 1, to: today) ?? today }

    /// Keeps dates fresh if onboarding stays open across midnight.
    func syncClock(to date: Date) {
        now = date
        if nextPayday < tomorrow {
            nextPayday = tomorrow
        }
    }

    // Store a protected checkpoint separately from the ledger. Never persist
    // file-picker URLs, simulated expenses, permission state or purchase state.
    private struct Draft: Codable {
        let step: Int
        let primary: Card
        let balanceText: String
        let additional: [Card]
        let reserve: Int
        let rhythm: PayRhythm
        let nextPayday: Date
        let anchor: Int?
        let bills: [BillDraft]
    }

    func checkpoint(at url: URL) throws {
        guard !completed, step <= .reveal else { return }
        let value = Draft(step: step.rawValue, primary: startingCard, balanceText: balance.text,
                          additional: additional, reserve: reserve, rhythm: rhythm,
                          nextPayday: nextPayday, anchor: monthlyAnchor, bills: bills)
        let data = try JSONEncoder().encode(value)
        try data.write(to: url, options: [.atomic, .completeFileProtection])
    }

    @discardableResult
    func resume(at url: URL) -> Bool {
        guard step == .welcome, let data = try? Data(contentsOf: url),
              let draft = try? JSONDecoder().decode(Draft.self, from: data),
              let savedStep = OnboardingStep(rawValue: draft.step), savedStep <= .reveal,
              draft.reserve >= 0, draft.primary.openingBalance >= 0,
              draft.balanceText.count <= AmountInput.maxWholeDigits + 10,
              draft.balanceText.allSatisfy({ $0.isASCII && ($0.isNumber || $0 == ".") }),
              Set(draft.additional.map(\.id)).count == draft.additional.count,
              draft.additional.allSatisfy({ $0.currencyCode == draft.primary.currencyCode && $0.openingBalance >= 0 }),
              Set(draft.bills.map(\.id)).count == draft.bills.count,
              draft.bills.allSatisfy({ $0.amount > 0 }) else { return false }
        currencyCode = draft.primary.currencyCode
        cardName = draft.primary.name
        cardTint = draft.primary.tint
        pickedBank = true
        balance = AmountInput(fractionDigits: balance.fractionDigits, text: draft.balanceText)
        includePrimary = draft.primary.isSpendable
        additional = draft.additional
        reserve = draft.reserve
        rhythm = draft.rhythm
        nextPayday = max(tomorrow, draft.nextPayday)
        monthlyAnchor = draft.nextPayday < tomorrow ? nil : draft.anchor
        for bill in draft.bills { save(bill) }
        step = draft.nextPayday < tomorrow && savedStep > .payday ? .payday : savedStep
        return true
    }

    // MARK: Navigation

    var canGoBack: Bool {
        switch step {
        case .welcome, .firstPayment: false
        default: step.previous != nil
        }
    }

    var canContinue: Bool {
        switch step {
        case .card: hasEnteredBalance && reserve <= spendableCash && !cardName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        case .reveal: !completed && reserve <= spendableCash
        default: true
        }
    }

    func next() { _ = next(at: .now) }

    @discardableResult
    func next(beforeAdvance: (() -> Void)? = nil, at now: ContinuousClock.Instant) -> Bool {
        guard canContinue, let next = step.next, settled(at: now) else { return false }
        beforeAdvance?()
        isMovingBack = false
        step = next
        return true
    }

    /// A permission result belongs only to the visit that requested it.
    @discardableResult
    func completeReminderRequest(visit: UUID, at now: ContinuousClock.Instant = .now) -> Bool {
        guard step == .reminders, visitID == visit else { return false }
        return next(at: now)
    }

    /// Commit only once the transition has been accepted.
    @discardableResult
    func finishReveal(in store: MoneyStore, at now: ContinuousClock.Instant = .now) -> Bool {
        guard step == .reveal, !store.isWriteBlocked else { return false }
        guard canContinue, settled(at: now) else { return false }
        completed = commit(to: store)
        saveFailed = !completed
        return completed
    }

    func back() { back(at: .now) }

    func back(at now: ContinuousClock.Instant) {
        guard !completed, canGoBack, let previous = step.previous else { return }
        if isMovingBack, !settled(at: now) { return }
        lastMove = now
        isMovingBack = true
        step = previous
    }

    /// The last step change. A second tap during the push is ignored, so a double tap
    /// can't skip a screen (for example straight past the first payment).
    @ObservationIgnored private var lastMove: ContinuousClock.Instant?

    private func settled(at now: ContinuousClock.Instant = .now) -> Bool {
        if let lastMove, now - lastMove < .milliseconds(350) { return false }
        lastMove = now
        return true
    }

    /// Steps whose arrival motion has played (Card's stack rising, Payday's calendar
    /// opening). Going back shows them settled: an introduction plays once.
    @ObservationIgnored private var introduced: Set<OnboardingStep> = []

    /// True the first time it's asked for `step`, false after.
    func isFirstVisit(_ step: OnboardingStep) -> Bool {
        introduced.insert(step).inserted
    }

    /// From the number screen when bills are more than the money.
    func goToCards() {
        lastMove = .now
        isMovingBack = true
        step = .card
    }

    func goToBills() {
        lastMove = ContinuousClock.now
        isMovingBack = true
        step = .bills
    }

    func markCardNamed() { pickedBank = true }

    func refreshBanks(locale: Locale) {
        banks = BankSuggestion.suggestions(for: bankRegion, locale: locale)
        if !pickedBank, let first = banks.first {
            cardName = first.name
            cardTint = first.tint
        }
    }

    func pickBank(_ bank: BankSuggestion) {
        pickedBank = true
        cardName = bank.name
        cardTint = bank.tint
    }

    // MARK: Bills

    /// The bill already added for this preset, or a new one with a suggested date.
    func draft(for preset: BillPreset) -> BillDraft {
        bills.first { $0.preset == preset }
            ?? BillDraft(id: UUID(), preset: preset, amount: 0, dueDate: suggestedDueDate(for: preset))
    }

    func save(_ draft: BillDraft) {
        var draft = draft
        draft.dueDate = min(max(draft.dueDate, today), lastDayBeforePayday)
        if let index = bills.firstIndex(where: { $0.id == draft.id }) {
            bills[index] = draft
        } else {
            bills.append(draft)
        }
        bills.sort { $0.dueDate < $1.dueDate }
    }

    func remove(_ draft: BillDraft) {
        bills.removeAll { $0.id == draft.id }
    }

    func isAdded(_ draft: BillDraft) -> Bool {
        bills.contains { $0.id == draft.id }
    }

    var presetsNotAdded: [BillPreset] {
        BillPreset.allCases.filter { preset in !bills.contains { $0.preset == preset } }
    }

    /// Bills are due before payday, so the last possible date is the day before it.
    var lastDayBeforePayday: Date {
        max(today, calendar.date(byAdding: .day, value: -1, to: plan.end) ?? today)
    }

    private func suggestedDueDate(for preset: BillPreset) -> Date {
        let proposed = calendar.date(byAdding: .day, value: preset.dueOffsetDays, to: today) ?? today
        return min(proposed, lastDayBeforePayday)
    }

    // MARK: The real calculation

    var plan: SpendingPlan {
        let end = max(calendar.startOfDay(for: nextPayday), tomorrow)
        // The rhythm is what makes the next cycle open by itself, and the opening
        // cash is what the next one is worked out from.
        var result = SpendingPlan(
            limit: money(spendableCash),
            start: today,
            end: end,
            rhythm: rhythm,
            cycleOpeningCash: spendableCash,
            monthlyAnchorDay: rhythm == .monthly ? (monthlyAnchor ?? calendar.component(.day, from: end)) : nil
        )
        result.setAside = reserve > 0 ? reserve : nil
        return result
    }

    var plannedBills: [Bill] {
        bills.map { draft in
            Bill(
                id: draft.id,
                name: AppLanguage.localized(draft.preset.title),
                amount: money(draft.amount),
                dueDate: min(max(draft.dueDate, today), lastDayBeforePayday),
                systemImage: draft.preset.systemImage
            )
        }
    }

    // Long periods may contain multiple occurrences. Match the ledger,
    // which also keeps the next occurrence beyond the end for rollover.
    var previewBills: [BillDraft] {
        let end = plan.end
        let occurrences = CycleRoller.materialize(plannedBills, before: end, calendar: calendar)
        return bills.map { draft in
            var total = draft
            total.amount = occurrences.filter { $0.recurringID == draft.id && $0.dueDate < end }
                .map { $0.amount.minorUnits }.clampedSum
            return total
        }
    }

    var billsTotal: Int {
        previewBills.reduce(0) { $0.addingClamped($1.amount) }
    }

    var allowance: DailyAllowance {
        AllowanceCalculator.compute(plan: plan, payments: [],
                                    bills: CycleRoller.materialize(plannedBills, before: plan.end, calendar: calendar),
                                    now: now, calendar: calendar)
    }

    var daysToPayday: Int {
        AllowanceCalculator.daysLeft(from: today, to: plan.end, calendar: calendar)
    }

    var billsExceedMoney: Bool {
        allowance.dailyAmount <= 0
    }

    func money(_ minorUnits: Int) -> Money {
        Money(minorUnits: minorUnits, currencyCode: currencyCode)
    }

    /// Whole amounts without ".00"; cents only when there are some.
    func formatted(_ minorUnits: Int, locale: Locale = .current) -> String {
        money(minorUnits).formatted(locale: locale, showsFraction: minorUnits % minorUnitScale != 0)
    }

    private var minorUnitScale: Int {
        let digits = max(0, min(CurrencyInfo.fractionDigits(for: currencyCode), 9))
        var scale = 1
        for _ in 0..<digits { scale *= 10 }
        return scale
    }

    // MARK: First payment

    /// Coffee, a taxi and lunch, sized to this person's own daily number.
    var examples: [ExamplePayment] {
        let daily = Double(max(allowance.dailyAmount, 0))
        return [
            ExamplePayment(id: 0, note: AppLanguage.localized("Coffee"), category: .eatingOut, amount: rounded(daily * 0.06)),
            ExamplePayment(id: 1, note: AppLanguage.localized("Taxi home"), category: .transport, amount: rounded(daily * 0.09)),
            ExamplePayment(id: 2, note: AppLanguage.localized("Lunch"), category: .eatingOut, amount: rounded(daily * 0.15)),
        ]
    }

    /// A price people actually pay: 1,500 rather than 1,584. Never below one whole unit.
    private func rounded(_ minorUnits: Double) -> Int {
        let scale = Double(minorUnitScale)
        let whole = max(minorUnits / scale, 1)
        let step = max(pow(10, floor(log10(whole))) / 2, 1)
        let result = (whole / step).rounded() * step * scale
        guard result.isFinite, result < Double(Int.max) else { return Int.max }
        return max(minorUnitScale, Int(result))
    }

    /// A demo selection never writes or deletes transactions.
    func logExample(_ example: ExamplePayment) {
        firstPayment = example
    }

    /// Voice entries are real payments, not examples to be replaced by later taps.
    func recordSpokenPayments(in store: MoneyStore, excluding existingIDs: Set<Payment.ID>) {
        let saved = store.payments.filter { !existingIDs.contains($0.id) && $0.addedBy == nil }
        guard !saved.isEmpty else { return }
        spokenFirstPayments.append(contentsOf: saved.filter { payment in
            !spokenFirstPayments.contains(where: { $0.id == payment.id })
        })
        store.clearUndo()
    }

    // MARK: Finish

    var startingCard: Card {
        Card(id: cardID, name: cardName, currencyCode: currencyCode, tint: cardTint, openingBalance: balance.minorUnits, isSpendable: includePrimary)
    }

    @discardableResult
    func commit(to store: MoneyStore) -> Bool {
        guard store.start(with: plan, bills: plannedBills, card: startingCard, additional: additional) else { return false }
        firstPayment = nil
        spokenFirstPayments = []
        return true
    }
}
