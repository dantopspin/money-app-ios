import Foundation

/// Conservative, read-only detection. Never creates or settles a bill automatically.
enum RecurringSuggestions {
    struct Candidate: Identifiable, Equatable {
        var id: String
        var name: String
        var amount: Money
        var category: SpendCategory
        var nextDue: Date
        var repeats: Bill.Repeat
        var evidenceCount: Int
    }

    static func candidates(payments: [Payment], bills: [Bill], today: Date, calendar: Calendar) -> [Candidate] {
        let existing = Set(bills.map { MerchantRule.normalized($0.name) })
        let cutoff = calendar.date(byAdding: .day, value: -280, to: today) ?? today
        let tomorrow = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: today)) ?? today
        var groups: [String: [Payment]] = [:]
        for payment in payments where payment.date >= cutoff && payment.date < tomorrow &&
            payment.isEveryday && payment.addedBy == nil && payment.amount.minorUnits > 0 {
            let merchant = MerchantRule.normalized(payment.note)
            guard !merchant.isEmpty, !existing.contains(merchant) else { continue }
            groups[merchant + "|" + payment.amount.currencyCode, default: []].append(payment)
        }
        return groups.compactMap { key, records in
            let ordered = records.sorted { $0.date < $1.date }
            guard ordered.count >= 3, let last = ordered.last,
                  ordered.allSatisfy({ $0.amount == last.amount && $0.category == last.category }) else { return nil }
            let days = ordered.map { calendar.startOfDay(for: $0.date) }
            let gaps = zip(days, days.dropFirst()).map { calendar.dateComponents([.day], from: $0.0, to: $0.1).day ?? 0 }
            let repeatType: Bill.Repeat
            let component: Calendar.Component
            let stride: Int
            if gaps.allSatisfy({ (6...8).contains($0) }) {
                repeatType = .weekly; component = .day; stride = 7
            } else if gaps.allSatisfy({ (13...15).contains($0) }) {
                repeatType = .everyTwoWeeks; component = .day; stride = 14
            } else if gaps.allSatisfy({ (27...32).contains($0) }) {
                repeatType = .monthly; component = .month; stride = 1
            } else if gaps.allSatisfy({ (89...93).contains($0) }) {
                repeatType = .everyThreeMonths; component = .month; stride = 3
            } else { return nil }
            let due: Date
            if component == .month {
                // February must not permanently pull a month-end renewal forward.
                // Only a last payment on the month's final day can have been shortened; any
                // other day is the real one, even if an earlier payment fell on the 31st.
                let lastDay = calendar.startOfDay(for: last.date)
                let wasShortened = calendar.date(byAdding: .day, value: 1, to: lastDay)
                    .map { calendar.component(.day, from: $0) == 1 } ?? false
                let dayNumbers = days.map { calendar.component(.day, from: $0) }
                let anchor = (wasShortened ? dayNumbers.max() : dayNumbers.last) ?? 1
                due = PayRhythm.monthlyBoundary(from: last.date, by: stride, anchorDay: anchor, calendar: calendar)
            } else if let next = calendar.date(byAdding: component, value: stride, to: calendar.startOfDay(for: last.date)),
                  next >= today {
                due = next
            } else { return nil }
            guard due >= today else { return nil }
            return Candidate(id: key, name: last.note, amount: last.amount, category: last.category,
                             nextDue: due, repeats: repeatType, evidenceCount: ordered.count)
        }.sorted { $0.nextDue < $1.nextDue || ($0.nextDue == $1.nextDue && $0.id < $1.id) }
    }
}
