import Foundation
import Observation

@MainActor
@Observable
final class OnboardingModel {
    private(set) var step: OnboardingStep = .welcome
    /// Drives the push direction of the step transition.
    private(set) var isMovingBack = false

    var goals: Set<OnboardingGoal> = []
    var pain: OnboardingPain?
    /// Picking a rhythm suggests the next payday; the date picker can then change it.
    var rhythm: PayRhythm? {
        didSet {
            if let rhythm, rhythm != oldValue {
                nextPayday = calendar.date(byAdding: .day, value: rhythm.defaultDaysToPayday, to: today) ?? nextPayday
            }
        }
    }
    var nextPayday: Date
    var moneyNow: AmountInput
    var bills: Set<BillPreset> = []
    /// The plan picked on the trial screen.
    var trialProductID = PurchaseManager.yearlyID
    /// True while a purchase sheet is up, so the button can't be double-tapped.
    var isPurchasing = false

    /// Main currency, picked on the first screen. Changing it clears the amount typed.
    var currencyCode: String {
        didSet {
            if currencyCode != oldValue {
                moneyNow = AmountInput(fractionDigits: CurrencyInfo.fractionDigits(for: currencyCode))
            }
        }
    }
    let now: Date
    let calendar: Calendar

    init(now: Date = .now, calendar: Calendar = .current, currencyCode: String = Locale.current.currency?.identifier ?? "GBP") {
        self.now = now
        self.calendar = calendar
        self.currencyCode = currencyCode
        let start = calendar.startOfDay(for: now)
        nextPayday = calendar.date(byAdding: .day, value: 14, to: start) ?? start
        moneyNow = AmountInput(fractionDigits: CurrencyInfo.fractionDigits(for: currencyCode))
    }

    private var today: Date { calendar.startOfDay(for: now) }

    // MARK: Navigation

    var canGoBack: Bool {
        switch step {
        case .welcome, .building, .result: false
        default: step.previous != nil
        }
    }

    var canContinue: Bool {
        switch step {
        case .goal: !goals.isEmpty
        case .pain: pain != nil
        case .payRhythm: rhythm != nil
        case .moneyNow: !moneyNow.isEmpty
        default: true
        }
    }

    func next() {
        guard let next = step.next else { return }
        isMovingBack = false
        step = next
    }

    func back() {
        guard canGoBack, let previous = step.previous else { return }
        isMovingBack = true
        step = previous
    }

    /// From the result screen when bills are more than money.
    func changeAnswers() {
        isMovingBack = true
        step = .moneyNow
    }

    func toggleGoal(_ goal: OnboardingGoal) {
        if goals.contains(goal) {
            goals.remove(goal)
        } else if goals.count < 2 {
            goals.insert(goal)
        }
    }

    func toggleBill(_ bill: BillPreset) {
        if bills.contains(bill) {
            bills.remove(bill)
        } else {
            bills.insert(bill)
        }
    }

    // MARK: The real calculation

    var plan: SpendingPlan {
        let end = max(calendar.startOfDay(for: nextPayday), calendar.date(byAdding: .day, value: 1, to: today) ?? today)
        return SpendingPlan(limit: Money(minorUnits: moneyNow.minorUnits, currencyCode: currencyCode), start: today, end: end)
    }

    var plannedBills: [Bill] {
        let end = plan.end
        return bills.sorted { $0.dueOffsetDays < $1.dueOffsetDays }.map { preset in
            let proposed = calendar.date(byAdding: .day, value: preset.dueOffsetDays, to: today) ?? today
            let lastDay = calendar.date(byAdding: .day, value: -1, to: end) ?? today
            return Bill(
                name: String(localized: preset.title),
                amount: Money(minorUnits: guess(for: preset), currencyCode: currencyCode),
                dueDate: min(proposed, max(today, lastDay)),
                systemImage: preset.systemImage
            )
        }
    }

    var billsTotal: Money {
        Money(minorUnits: plannedBills.reduce(0) { $0 + $1.amount.minorUnits }, currencyCode: currencyCode)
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

    /// Bill guesses are in GBP pence; scale them for currencies with other minor units.
    private func guess(for preset: BillPreset) -> Int {
        let digits = CurrencyInfo.fractionDigits(for: currencyCode)
        switch digits {
        case 0: return preset.guessMinorUnits / 100
        case 3: return preset.guessMinorUnits * 10
        default: return preset.guessMinorUnits
        }
    }

    // MARK: Finish

    var startingCard: Card {
        Card(name: String(localized: "Everyday"), currencyCode: currencyCode, tint: .violet, openingBalance: moneyNow.minorUnits)
    }
}
