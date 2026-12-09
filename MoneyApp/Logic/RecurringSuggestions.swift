import Foundation

/// Conservative, read-only detection. Never creates or settles a bill automatically.
enum RecurringSuggestions {
    struct Candidate: Identifiable {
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
        let cutoff = calendar.date(byAdding: .day, value: -180, to: today) ?? today
        let groups = Dictionary(grouping: payments.filter {
            $0.kind == .moneyOut && $0.billID == nil && $0.addedBy == nil &&
            $0.amount.minorUnits > 0 && $0.date >= cutoff &&
            calendar.startOfDay(for: $0.date) <= today && !MerchantRule.normalized($0.note).isEmpty
        }) { payment in
            MerchantRule.normalized(payment.note) + "|" + payment.amount.currencyCode
        }
        return groups.compactMap { key, records in
            let ordered = records.sorted { $0.date < $1.date }
            guard ordered.count >= 3, let last = ordered.last,
                  !existing.contains(MerchantRule.normalized(last.note)),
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
            } else { return nil }
            guard let due = calendar.date(byAdding: component, value: stride, to: calendar.startOfDay(for: last.date)),
                  due > today else { return nil }
            return Candidate(id: key, name: last.note, amount: last.amount, category: last.category,
                             nextDue: due, repeats: repeatType, evidenceCount: ordered.count)
        }.sorted { $0.nextDue < $1.nextDue || ($0.nextDue == $1.nextDue && $0.id < $1.id) }
    }
}
