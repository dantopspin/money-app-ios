import Foundation

/// Compare scheduled renewal amounts with the most recent paid obligation in the
/// same explicitly linked subscription. Never infer identity from a merchant name
/// or compare different currencies or billing intervals.
enum SubscriptionPriceChange {
    struct Change: Equatable {
        let previous: Money
        let upcoming: Money
        var increased: Bool { upcoming.minorUnits > previous.minorUnits }
    }

    static func changes(for active: [Bill], history: [Bill]) -> [UUID: Change] {
        let paid = Dictionary(grouping: history.filter {
            $0.isSubscription == true && $0.isPaid
        }, by: \.subscriptionIdentity)
        var result: [UUID: Change] = [:]
        for bill in active where bill.isSubscription == true && !bill.isPaid && bill.amount.minorUnits > 0 {
            guard let previous = paid[bill.subscriptionIdentity]?.filter({
                $0.dueDate < bill.dueDate
            }).max(by: {
                if $0.dueDate != $1.dueDate { return $0.dueDate < $1.dueDate }
                return $0.id.uuidString < $1.id.uuidString
            }),
            previous.amount.currencyCode == bill.amount.currencyCode,
            previous.repeats == bill.repeats,
            previous.amount.minorUnits > 0,
            previous.amount.minorUnits != bill.amount.minorUnits else { continue }
            result[bill.subscriptionIdentity] = Change(previous: previous.amount, upcoming: bill.amount)
        }
        return result
    }
}
