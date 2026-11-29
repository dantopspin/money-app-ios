import StoreKit

extension Product {
    /// "a year", "a month": from the subscription period, so it stays right if the
    /// product changes in App Store Connect.
    var periodText: String {
        guard let period = subscription?.subscriptionPeriod else { return "" }
        return period.unitText
    }

    /// Free-trial length in days from the introductory offer, if there is a free one.
    var freeTrialDays: Int? {
        guard let offer = subscription?.introductoryOffer, offer.paymentMode == .freeTrial else { return nil }
        return offer.period.dayCount * offer.periodCount
    }

    /// For the yearly plan: what it works out to per month, in the store's currency.
    var monthlyEquivalent: String? {
        guard let period = subscription?.subscriptionPeriod, period.unit == .year else { return nil }
        let months = Decimal(12 * period.value)
        return (price / months).formatted(priceFormatStyle)
    }
}

extension Product.SubscriptionPeriod {
    var dayCount: Int {
        switch unit {
        case .day: value
        case .week: value * 7
        case .month: value * 30
        case .year: value * 365
        @unknown default: value
        }
    }

    var unitText: String {
        switch unit {
        case .day: inflected("^[\(value) day](inflect: true)")
        case .week: value == 1 ? String(localized: "a week") : inflected("^[\(value) week](inflect: true)")
        case .month: value == 1 ? String(localized: "a month") : inflected("^[\(value) month](inflect: true)")
        case .year: value == 1 ? String(localized: "a year") : inflected("^[\(value) year](inflect: true)")
        @unknown default: ""
        }
    }
}
