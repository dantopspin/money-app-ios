import Foundation
import Observation

/// State for the Add sheet. Logic lives here so it can be tested without views.
@MainActor
@Observable
final class AddPaymentModel {
    var kind: Payment.Kind {
        didSet {
            guard kind != oldValue else { return }
            merchantSuggestion = nil
            hasManualCategory = false
            suggestedCategory = nil
        }
    }
    private var hasManualCategory = false
    var input: AmountInput
    var category: SpendCategory
    /// What money in was: pay, a refund, a gift. Kept apart so switching back and
    /// forth between Expense and Income doesn't lose either choice.
    var incomeCategory: SpendCategory
    /// Picked from the note (a past payment with the same note). Marked on its chip.
    private(set) var suggestedCategory: SpendCategory?
    @ObservationIgnored private var foldedNoteIndexKey: (count: Int, firstID: UUID?, lastID: UUID?, revision: Int?) = (0, nil, nil, nil)
    private(set) var merchantSuggestion: Payment?
    @ObservationIgnored private var foldedNoteIndex: [(index: Int, foldedNote: String)] = []
    @ObservationIgnored private var exactNotes: [Payment.Kind: [String: Int]] = [:]
    var cardID: Card.ID? {
        didSet {
            if cardID != oldValue {
                if cardID == destinationCardID { destinationCardID = nil }
                resetTransferQuote()
            }
        }
    }
    var destinationCardID: Card.ID? {
        didSet { if destinationCardID != oldValue { resetTransferQuote() } }
    }
    var receivedMajor: Decimal?
    private(set) var receivedIsManual = false
    private(set) var transferRate: Decimal?
    private(set) var transferRateDate: Date?

    func resetTransferQuote() {
        receivedIsManual = false
        receivedMajor = nil
        transferRate = nil
        transferRateDate = nil
    }

    func setReceivedManually(_ value: Decimal?) {
        receivedIsManual = value != nil
        receivedMajor = value
    }

    func updateTransferQuote(from source: String, to destination: String, rates: RateTable?) {
        guard kind == .move, source != destination else { return }
        transferRate = rates?.rate(from: source, to: destination)
        transferRateDate = transferRate == nil ? nil : rates?.updatedAt
        guard !receivedIsManual else { return }
        let amount = Money(minorUnits: input.minorUnits, currencyCode: source)
        receivedMajor = input.canCommit ? rates?.convert(amount, to: destination)?.decimalValue : nil
    }
    var note: String
    var date: Date
    var attachmentFilename: String?
    private(set) var followsToday = true

    func selectDate(_ value: Date) {
        followsToday = false
        date = value
    }

    func selectToday(_ value: Date) {
        followsToday = !isEditing
        date = value
    }

    func updateToday(_ value: Date) {
        guard !isEditing, followsToday else { return }
        date = value
    }
    /// Set when editing an existing payment (or fixing a caught one).
    let editingID: UUID?
    let billID: Bill.ID?
    /// The payment being edited, so its old amount isn't counted twice.
    private let original: Payment?
    @ObservationIgnored private var hasStarted = false
    /// Bumped on every accepted key, for a light haptic.
    private(set) var keyTicks = 0
    /// Bumped when a key is refused, for an error haptic.
    private(set) var refusedTicks = 0

    init(editing payment: Payment?, currencyCode: String) {
        kind = payment?.kind ?? .moneyOut
        input = payment.map { AmountInput(money: $0.amount) } ?? AmountInput(fractionDigits: CurrencyInfo.fractionDigits(for: currencyCode))
        category = payment.flatMap { saved -> SpendCategory? in saved.kind == .moneyIn ? nil : saved.category } ?? .groceries
        incomeCategory = payment.flatMap { saved -> SpendCategory? in saved.kind == .moneyIn ? saved.category : nil } ?? .income
        cardID = payment?.cardID
        destinationCardID = payment?.destinationCardID
        receivedMajor = payment?.destinationAmount?.decimalValue
        receivedIsManual = payment?.destinationAmount != nil
        note = payment?.note ?? ""
        date = payment?.date ?? .now
        attachmentFilename = payment?.attachmentFilename
        editingID = payment?.id
        billID = payment?.billID
        original = payment
    }

    /// A new payment that starts as a copy of `template`: Today's Log again → Edit amount.
    /// Its amount, category, card and note are filled in; it is dated when the sheet
    /// starts and saved as a new payment, never over the one it was copied from.
    convenience init(template: Payment) {
        self.init(editing: nil, currencyCode: template.amount.currencyCode)
        kind = template.kind
        input = AmountInput(money: template.amount)
        if template.kind == .moneyIn {
            incomeCategory = template.category
        } else {
            category = template.category
        }
        hasManualCategory = true
        cardID = template.cardID
        if template.kind == .move {
            destinationCardID = template.destinationCardID
            receivedMajor = template.destinationAmount?.decimalValue
            receivedIsManual = template.destinationAmount != nil
        }
        note = template.note
    }

    /// When the sheet appears. The store isn't known any earlier: a new payment takes
    /// its clock, its card, and that currency's decimals. One being edited keeps its own.
    func start(in store: MoneyStore) {
        guard !hasStarted else { return }
        hasStarted = true
        if cardID == nil { cardID = store.defaultCard?.id }
        guard !isEditing else { return }
        date = store.refreshTransactionClock()
        matchCurrency(currencyCode(in: store))
    }

    /// Amounts are typed in the picked card's currency; the store converts them
    /// to the plan currency at today's rate when saving.
    func currencyCode(in store: MoneyStore) -> String {
        cardID.flatMap { store.card(id: $0) }?.currencyCode ?? store.currencyCode
    }

    var isEditing: Bool { editingID != nil }

    var canSave: Bool { input.canCommit && cardID != nil }

    func press(_ key: AmountInput.Key) {
        if input.press(key) {
            keyTicks += 1
        } else {
            refusedTicks += 1
        }
    }

    /// A tap is explicit even when the chip is already selected.
    func selectCategory(_ selection: SpendCategory) {
        switch kind {
        case .moneyOut: category = selection
        case .moneyIn: incomeCategory = selection
        case .move: return
        }
        hasManualCategory = true
        suggestedCategory = nil
    }

    /// Picks "what for" from the note when it matches a past payment's note.
    func suggestCategory(from payments: [Payment], rules: [MerchantRule] = [], revision: Int? = nil) {
        let query = MerchantRule.normalized(note)
        suggestedCategory = nil
        merchantSuggestion = nil
        guard !query.isEmpty, !isEditing, kind != .move else { return }
        let key = (payments.count, payments.first?.id, payments.last?.id, revision)
        if revision == nil || foldedNoteIndexKey != key {
            foldedNoteIndexKey = key
            // Keep the newest entry for each exact note before sorting and folding.
            // A repeated merchant costs one substring comparison per keystroke.
            struct Key: Hashable {
                let kind: Payment.Kind
                let note: String
            }
            var latest: [Key: Int] = [:]
            for (index, payment) in payments.enumerated() where !payment.note.isEmpty && payment.kind != .move && payment.addedBy == nil {
                let item = Key(kind: payment.kind, note: payment.note)
                if let old = latest[item], payments[old].date > payment.date { continue }
                latest[item] = index
            }
            foldedNoteIndex = latest.values.sorted { lhs, rhs in
                let left = payments[lhs].date
                let right = payments[rhs].date
                return left != right ? left > right : lhs > rhs
            }.map { index in
                (index, MerchantRule.normalized(payments[index].note))
            }
            exactNotes = [:]
            for item in foldedNoteIndex.reversed() {
                exactNotes[payments[item.index].kind, default: [:]][item.foldedNote] = item.index
            }
        }
        let exact = exactNotes[kind]?[query]
        let prefix = exact ?? foldedNoteIndex.first {
            payments[$0.index].kind == kind && $0.foldedNote.hasPrefix(query)
        }?.index
        if kind == .moneyOut, query.count >= 2 {
            // A typo is only ever offered for explicit completion. Limit fuzzy
            // matching to recent short notes so typing stays predictable.
            let completion = prefix ?? foldedNoteIndex.prefix(64).first {
                payments[$0.index].kind == kind && MerchantRule.closeSpelling(query, $0.foldedNote)
            }?.index
            if let completion, payments[completion].isEveryday { merchantSuggestion = payments[completion] }
        }
        guard !hasManualCategory else { return }
        let category = MerchantRule.match(note: note, kind: kind, rules: rules) ?? (prefix ??
            foldedNoteIndex.first { payments[$0.index].kind == kind && $0.foldedNote.contains(query) }?.index)
            .map { payments[$0].category }
        guard let category else { return }
        if kind == .moneyIn { incomeCategory = category } else { self.category = category }
        suggestedCategory = category
    }

    /// Completing a merchant never copies an old amount, date or attachment.
    func merchantChoice(in store: MoneyStore) -> (name: String, account: Card?)? {
        guard let item = merchantSuggestion, kind == .moneyOut, !isEditing,
              foldedNoteIndexKey.revision == store.paymentsRevision else { return nil }
        let account = store.activeCards.first {
            $0.id == item.cardID && $0.id != cardID && $0.isSpendable &&
                $0.currencyCode == item.amount.currencyCode && $0.currencyCode == currencyCode(in: store)
        }
        guard item.note != note || account != nil else { return nil }
        return (item.note, account)
    }

    /// Cards can have their own currency. When the picked card's currency has
    /// different decimals (JPY vs GBP), keep the whole units rather than wiping to 0.
    func matchCurrency(_ code: String) {
        let digits = CurrencyInfo.fractionDigits(for: code)
        guard digits != input.fractionDigits else { return }
        if !input.isEmpty && !input.isCalculating {
            let major = Decimal(input.minorUnits) / Money.scale(input.fractionDigits)
            if let preserved = Money.checked(major: major, currencyCode: code), preserved.minorUnits > 0 {
                input = AmountInput(money: preserved)
                return
            }
        }
        input = AmountInput(fractionDigits: digits)
    }

    /// The card's balance without the payment being edited, so "After this" is right.
    func balanceBefore(_ card: Card, in store: MoneyStore) -> Money {
        let balance = store.balance(of: card)
        guard let original, original.date < store.effectiveDateCutoff else { return balance }
        if original.kind == .move, original.destinationCardID == card.id, let received = original.destinationAmount {
            return received.currencyCode == card.currencyCode ? balance - received : balance
        }
        guard original.cardID == card.id, original.amount.currencyCode == card.currencyCode else { return balance }
        return original.kind == .moneyIn ? balance - original.amount : balance + original.amount
    }

    /// What today's number does after this payment, in plan-currency minor units.
    enum Meter: Equatable {
        case moneyIn
        case goesTo(cardName: String)
        case left(Int)
        case over(Int)
        case countsOn(Date)
        /// `converted` is set when the amount is typed in another currency.
        case leftAfter(Int, converted: Money?)
        case overAfter(Int, converted: Money?)
    }

    /// Hidden while editing and for bill payments, which don't come out of today.
    func meter(in store: MoneyStore) -> Meter? {
        guard !isEditing, billID == nil else { return nil }
        if kind == .moneyIn {
            guard !input.isEmpty, let card = cardID.flatMap({ store.card(id: $0) }) else { return .moneyIn }
            return .goesTo(cardName: card.name)
        }
        guard kind == .moneyOut else { return nil }

        let remaining = store.allowance.remainingToday
        if input.isEmpty {
            return remaining >= 0 ? .left(remaining) : .over(0.subtractingClamped(remaining))
        }
        guard store.calendar.isDate(date, inSameDayAs: store.now) else { return .countsOn(date) }
        let typed = Money(minorUnits: input.minorUnits, currencyCode: currencyCode(in: store))
        guard let inPlan = store.toPlanCurrency(typed) else { return nil }
        let converted = typed.currencyCode == store.currencyCode ? nil : inPlan
        let left = remaining.subtractingClamped(inPlan.minorUnits)
        return left >= 0
            ? .leftAfter(left, converted: converted)
            : .overAfter(0.subtractingClamped(left), converted: converted)
    }

    func makePayment(currencyCode: String, destinationCurrency: String? = nil) -> Payment? {
        guard canSave, let cardID else { return nil }
        let amount = Money(minorUnits: input.minorUnits, currencyCode: currencyCode)
        var destinationAmount: Money?
        if kind == .move {
            guard let destinationCardID, destinationCardID != cardID, let destinationCurrency else { return nil }
            if destinationCurrency == currencyCode { destinationAmount = amount }
            else {
                guard let receivedMajor, let received = Money.checked(major: receivedMajor, currencyCode: destinationCurrency), received.minorUnits > 0 else { return nil }
                destinationAmount = received
            }
        }
        var payment = Payment(
            id: editingID ?? UUID(),
            kind: kind,
            amount: amount,
            category: kind == .moneyIn ? incomeCategory : category,
            cardID: cardID,
            note: note.trimmingCharacters(in: .whitespaces),
            date: date,
            billID: billID,
            destinationCardID: kind == .move ? destinationCardID : nil,
            destinationAmount: destinationAmount
        )
        payment.attachmentFilename = attachmentFilename
        return payment
    }
}
