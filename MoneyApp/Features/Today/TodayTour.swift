import SwiftUI

/// The four stops of the first-run tour on Today. Replaces the old daily-number
/// and Check list tips, so new people get one short tour, not tips on top of it.
extension TourStop {
    static let todaysMoney = TourStop(
        order: 0,
        title: "Today's money",
        message: "What you can spend today. Bills before payday are already taken out, and it updates every morning.",
        shape: .circle,
        inset: 8
    )
    static let cards = TourStop(
        order: 1,
        title: "Your cards",
        message: "Swipe to see each card's balance. Tap one to see its payments.",
        inset: 6
    )
    static let checkList = TourStop(
        order: 2,
        title: "Check",
        message: "Apple Pay payments wait here. Keep the ones that are yours.",
        shape: .circle
    )
    static let addPayment = TourStop(
        order: 3,
        title: "Add a payment",
        message: "Type it, say it or snap a receipt. About five seconds.",
        shape: .circle
    )
}
