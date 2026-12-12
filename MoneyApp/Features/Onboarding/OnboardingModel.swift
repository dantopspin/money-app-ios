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
    /// Starts from the phone's region. Changing it clears the amounts typed in the old one.
    var currencyCode: String {
        didSet {
            guard currencyCode != oldValue else { return }
            balance = AmountInput(fractionDigits: CurrencyInfo.fractionDigits(for: currencyCode))
            bills.removeAll()
        }
    }
    /// Kept across going back, so the first payment stays on the same card.
    let cardID = UUID()

    // MARK: Payday

    /// Picking a rhythm suggests the next payday; the calendar can then change it.
    var rhythm: PayRhythm = .monthly {
        didSet {
            guard rhythm != oldValue else { return }
            nextPayday = calendar.date(byAdding: .day, value: rhythm.defaultDaysToPayday, to: today) ?? nextPayday
        }
    }
    var nextPayday: Date {
        didSet {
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
    private var firstPaymentID: Payment.ID?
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
        nextPayday = calendar.date(byAdding: .day, value: PayRhythm.monthly.defaultDaysToPayday, to: start) ?? start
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

    // MARK: Navigation

    var canGoBack: Bool {
        switch step {
        case .welcome, .firstPayment: false
        default: step.previous != nil
        }
    }

    var canContinue: Bool {
        switch step {
        case .card: !balance.isEmpty
        case .reveal: !billsExceedMoney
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
        return next(beforeAdvance: { self.commit(to: store) }, at: now)
    }

    func back() { back(at: .now) }

    func back(at now: ContinuousClock.Instant) {
        guard canGoBack, let previous = step.previous, settled(at: now) else { return }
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
    func goToBills() {
        lastMove = ContinuousClock.now
        isMovingBack = true
        step = .bills
    }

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
        return SpendingPlan(
            limit: money(balance.minorUnits),
            start: today,
            end: end,
            rhythm: rhythm,
            cycleOpeningCash: max(0, balance.minorUnits),
            monthlyAnchorDay: rhythm == .monthly ? calendar.component(.day, from: end) : nil
        )
    }

    var plannedBills: [Bill] {
        bills.map { draft in
            Bill(
                name: AppLanguage.localized(draft.preset.title),
                amount: money(draft.amount),
                dueDate: min(max(draft.dueDate, today), lastDayBeforePayday),
                systemImage: draft.preset.systemImage
            )
        }
    }

    var billsTotal: Int {
        bills.reduce(0) { $0.addingClamped($1.amount) }
    }

    var allowance: DailyAllowance {
        AllowanceCalculator.compute(plan: plan, payments: [], bills: plannedBills, now: now, calendar: calendar)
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

    /// Saves one example as a real payment. Tapping another replaces it, so only one is ever kept.
    func logExample(_ example: ExamplePayment, in store: MoneyStore) {
        let payment = Payment(amount: money(example.amount), category: example.category, cardID: cardID, note: example.note, date: now)
        guard store.save(payment) else { return }
        if let firstPaymentID, let previous = store.payments.first(where: { $0.id == firstPaymentID }) {
            store.delete(previous, offersUndo: false)
        }
        store.clearUndo()
        firstPaymentID = payment.id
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
        Card(id: cardID, name: cardName, currencyCode: currencyCode, tint: cardTint, openingBalance: balance.minorUnits)
    }

    /// Saves the plan for real, so the first payment lands on it. Safe to call again after going back.
    func commit(to store: MoneyStore) {
        store.start(with: plan, bills: plannedBills, card: startingCard)
        firstPayment = nil
        firstPaymentID = nil
        spokenFirstPayments = []
    }
}
