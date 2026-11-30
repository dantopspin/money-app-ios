import SwiftUI

/// The four stops of the first-run tour on Today. Replaces the old daily-number
/// and Check list tips, so new people get one short tour, not tips on top of it.
extension TourStop {
    static var todaysMoney: TourStop { TourStop(
        order: 0,
        title: "Today's money",
        message: "What you can spend today. Bills before payday are already taken out, and it updates every morning.",
        shape: .circle,
        inset: 8
    ) }
    static var cards: TourStop { TourStop(
        order: 1,
        title: "Your cards",
        message: "Swipe to see each card's balance. Tap one to see its payments.",
        inset: 6
    ) }
    static var checkList: TourStop { TourStop(
        order: 2,
        title: "Check",
        message: "Apple Pay payments wait here. Keep the ones that are yours.",
        shape: .circle
    ) }
    static var addPayment: TourStop { TourStop(
        order: 3,
        title: "Add a payment",
        message: "Type it, say it or snap a receipt. About five seconds.",
        shape: .circle
    ) }
}
