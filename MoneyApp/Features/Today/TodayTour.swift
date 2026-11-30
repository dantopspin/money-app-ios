import SwiftUI

/// The two stops of the first-run tour on Today. Replaces the old daily-number
/// and Check list tips, so new people get one short tour, not tips on top of it.
extension TourStop {
    static var todaysMoney: TourStop { TourStop(
        order: 0,
        title: "Today's money",
        message: "What you can spend today. Bills before payday are already taken out, and it updates every morning.",
        inset: 10
    ) }
    static var cards: TourStop { TourStop(
        order: 1,
        title: "Your cards",
        message: "Each card's balance at a glance. Tap one to raise it and see its latest payments.",
        inset: 6
    ) }
}
