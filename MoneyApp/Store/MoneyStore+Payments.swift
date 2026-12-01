import Foundation

extension MoneyStore {
    func save(_ payment: Payment) {
        let payment = withPlanAmount(payment)
        if let index = payments.firstIndex(where: { $0.id == payment.id }) {
            payments[index] = payment
        } else {
            payments.append(payment)
            offerUndo(.saved(payment))
        }
        persist()
    }

    func delete(_ payment: Payment, offersUndo: Bool = true) {
        guard let paymentIndex = payments.firstIndex(where: { $0.id == payment.id }) else { return }
        let removed = payments.remove(at: paymentIndex)
        var billPaidOn: Date?
        if let billID = removed.billID, let index = bills.firstIndex(where: { $0.id == billID }) {
            billPaidOn = bills[index].paidOn
            bills[index].paidOn = nil
        }
        if offersUndo {
            offerUndo(.deleted(removed, billPaidOn: billPaidOn))
        }
        persist()
    }

    func duplicate(_ payment: Payment) {
        let copy = Payment(
            kind: payment.kind,
            amount: payment.amount,
            planAmount: payment.planAmount,
            category: payment.category,
            cardID: payment.cardID,
            note: payment.note,
            date: now
        )
        save(copy)
    }

    func undoLastChange() {
        guard let change = lastChange else { return }
        clearUndo()
        switch change {
        case .saved(let payment):
            delete(payment, offersUndo: false)
        case .deleted(let payment, let billPaidOn):
            payments.append(payment)
            if let billID = payment.billID, let index = bills.firstIndex(where: { $0.id == billID }) {
                bills[index].paidOn = billPaidOn
            }
            persist()
        }
    }

    /// Plan's split: put money aside before payday. Clamped to what's free; 0 clears it.
    func setAside(_ minorUnits: Int) {
        let value = min(max(0, minorUnits), maxSetAside)
        plan.setAside = value == 0 ? nil : value
        persist()
    }

    /// "Mark paid": records the bill's payment and marks it paid today.
    func markPaid(_ bill: Bill) {
        guard let index = bills.firstIndex(where: { $0.id == bill.id }), !bills[index].isPaid else { return }
        guard let cardID = defaultCard?.id else { return }
        bills[index].paidOn = now
        let payment = withPlanAmount(
            Payment(amount: bill.amount, category: .bills, cardID: cardID, note: bill.name, date: now, billID: bill.id)
        )
        payments.append(payment)
        persist()
    }

    func saveSpoken(_ items: [SpokenPayment], cardID: Card.ID) {
        let code = card(id: cardID)?.currencyCode ?? currencyCode
        for item in items {
            let amount = Money(minorUnits: item.minorUnits, currencyCode: code)
            payments.append(withPlanAmount(Payment(kind: item.kind, amount: amount, category: item.category, cardID: cardID, note: item.note, date: now)))
            if let repeats = item.repeats, item.kind == .moneyOut {
                bills.append(Bill(name: item.note, amount: amount, dueDate: nextDueDate(after: now, repeats: repeats), repeats: repeats, systemImage: item.category.systemImage))
            }
        }
        persist()
    }

    func nextDueDate(after date: Date, repeats: Bill.Repeat) -> Date {
        CycleRoller.nextDueDate(after: date, repeats: repeats, calendar: calendar)
    }

    func catchPayment(amount: Money, merchant: String) {
        guard let cardID = defaultCard?.id else { return }
        let category = SpokenPaymentParser.guessCategory(for: merchant.lowercased())
        let duplicate = checkItems.contains { $0.amount == amount && $0.merchant == merchant }
            || payments.contains { $0.amount == amount && $0.note == merchant && calendar.isDate($0.date, inSameDayAs: now) }
        checkItems.append(CheckItem(amount: amount, merchant: merchant, source: .applePay, suggestedCategory: category, suggestedCardID: cardID, date: now, isMaybeDuplicate: duplicate))
        persist()
    }

    func addBill(_ bill: Bill) {
        bills.append(bill)
        persist()
    }

    // MARK: Check list

    func confirm(_ item: CheckItem) {
        checkItems.removeAll { $0.id == item.id }
        save(item.asPayment)
    }

    func reject(_ item: CheckItem) {
        checkItems.removeAll { $0.id == item.id }
        persist()
    }

    func confirmAll() {
        let items = checkItems
        checkItems.removeAll()
        payments.append(contentsOf: items.map { withPlanAmount($0.asPayment) })
        persist()
    }

    func resolveIfSaved(_ item: CheckItem) {
        guard payments.contains(where: { $0.id == item.id }) else { return }
        checkItems.removeAll { $0.id == item.id }
        persist()
    }
}
