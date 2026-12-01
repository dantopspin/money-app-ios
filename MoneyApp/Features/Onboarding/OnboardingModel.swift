import Foundation
import Observation

@MainActor
@Observable
final class OnboardingModel {
    private(set) var step: OnboardingStep = .welcome
    /// Drives the push direction of the step transition.
    private(set) var isMovingBack = false

    // MARK: Card

    let banks: [BankSuggestion]
    var cardName: String
    var cardTint: Card.Tint
    var balance: AmountInput
    var currencyCode: String {
        didSet {
            guard currencyCode != oldValue else { return }
            balance = AmountInput(fractionDigits: CurrencyInfo.fractionDigits(for: currencyCode))
            bills.removeAll()
        }
    }
    let cardID = UUID()

    // MARK: Payday

    var rhythm: PayRhythm = .monthly {
        didSet {
            guard rhythm != oldValue else { return }
            nextPayday = calendar.date(byAdding: .day, value: rhythm.defaultDaysToPayday, to: today) ?? nextPayday
        }
    }
    var nextPayday: Date

    // MARK: Bills

    private(set) var bills: [BillDraft] = []

    // MARK: First payment and Pro

    private(set) var firstPayment: ExamplePayment?
    private var firstPaymentID: Payment.ID?
    var trialProductID = PurchaseManager.yearlyID
    var isPurchasing = false

    let now: Date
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
        let banks = BankSuggestion.suggestions(for: region)
        self.banks = banks
        cardName = banks.first?.name ?? String(localized: "Everyday")
        cardTint = banks.first?.tint ?? .violet
        balance = AmountInput(fractionDigits: CurrencyInfo.fractionDigits(for: currencyCode))
        let start = calendar.startOfDay(for: now)
        nextPayday = calendar.date(byAdding: .day, value: PayRhythm.monthly.defaultDaysToPayday, to: start) ?? start
        #if DEBUG
        if let name = UserDefaults.standard.string(forKey: "screenshotOnboardingStep"),
           let jump = OnboardingStep.allCases.first(where: { "\($0)" == name }) {
            step = jump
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

    func next() {
        guard canContinue, let next = step.next, settled() else { return }
        isMovingBack = false
        step = next
    }

    func back() {
        guard canGoBack, let previous = step.previous, settled() else { return }
        isMovingBack = true
        step = previous
    }

    @ObservationIgnored private var lastMove: ContinuousClock.Instant?

    private func settled() -> Bool {
        let now = ContinuousClock.now
        if let lastMove, now - lastMove < .milliseconds(350) { return false }
        lastMove = now
        return true
    }

    @ObservationIgnored private var introduced: Set<OnboardingStep> = []

    func isFirstVisit(_ step: OnboardingStep) -> Bool {
        introduced.insert(step).inserted
    }

    func goToBills() {
        lastMove = ContinuousClock.now
        isMovingBack = true
        step = .bills
    }

    func pickBank(_ bank: BankSuggestion) {
        cardName = bank.name
        cardTint = bank.tint
    }

    // MARK: Bills

    func draft(for preset: BillPreset) -> BillDraft {
        bills.first { $0.preset == preset }
            ?? BillDraft(id: UUID(), preset: preset, amount: 0, dueDate: suggestedDueDate(for: preset))
    }

    func save(_ draft: BillDraft) {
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
        return SpendingPlan(
            limit: money(balance.minorUnits),
            start: today,
            end: end,
            rhythm: rhythm,
            cycleOpeningCash: max(0, balance.minorUnits)
        )
    }

    var plannedBills: [Bill] {
        bills.map { draft in
            Bill(
                name: String(localized: draft.preset.title),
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

    var examples: [ExamplePayment] {
        let daily = Double(max(allowance.dailyAmount, 0))
        return [
            ExamplePayment(id: 0, note: String(localized: "Coffee"), category: .eatingOut, amount: rounded(daily * 0.06)),
            ExamplePayment(id: 1, note: String(localized: "Taxi home"), category: .transport, amount: rounded(daily * 0.09)),
            ExamplePayment(id: 2, note: String(localized: "Lunch"), category: .eatingOut, amount: rounded(daily * 0.15)),
        ]
    }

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
        if let firstPaymentID, let previous = store.payments.first(where: { $0.id == firstPaymentID }) {
            store.delete(previous, offersUndo: false)
        }
        let payment = Payment(amount: money(example.amount), category: example.category, cardID: cardID, note: example.note, date: now)
        store.save(payment)
        store.clearUndo()
        firstPaymentID = payment.id
        firstPayment = example
    }

    // MARK: Finish

    var startingCard: Card {
        Card(id: cardID, name: cardName, currencyCode: currencyCode, tint: cardTint, openingBalance: balance.minorUnits)
    }

    func commit(to store: MoneyStore) {
        store.start(with: plan, bills: plannedBills, card: startingCard)
        firstPayment = nil
        firstPaymentID = nil
    }
}
