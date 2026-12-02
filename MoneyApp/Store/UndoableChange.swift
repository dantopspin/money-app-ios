import Foundation

/// The one change Undo can reverse: a payment just saved, or one just deleted.
enum UndoableChange: Equatable, Sendable {
    case saved(Payment)
    /// Keeps the linked bill's paid date so Undo can mark it paid again, and where
    /// the payment sat, so it goes back among payments of the same time in its place.
    case deleted(Payment, billPaidOn: Date?, place: Place)

    /// Where a deleted payment sat in the store, by its neighbours. Payments that
    /// share a time are shown in store order, so this is what keeps Undo exact.
    /// Neighbours, not only an index: a shared sync may add or remove payments
    /// before Undo, and an index alone would then point somewhere else.
    struct Place: Equatable, Sendable {
        var previousID: UUID?
        var nextID: UUID?
        var index: Int

        init(of id: UUID, in payments: [Payment]) {
            let index = payments.firstIndex { $0.id == id } ?? payments.count
            self.index = index
            previousID = index > 0 && index - 1 < payments.count ? payments[index - 1].id : nil
            nextID = index + 1 < payments.count ? payments[index + 1].id : nil
        }

        /// Where to insert it again: before the payment that followed it, else after
        /// the one before it, else where it was, as far as the list now reaches.
        func index(in payments: [Payment]) -> Int {
            if let nextID, let next = payments.firstIndex(where: { $0.id == nextID }) { return next }
            if let previousID, let previous = payments.firstIndex(where: { $0.id == previousID }) { return previous + 1 }
            return min(max(0, index), payments.count)
        }
    }

    var payment: Payment {
        switch self {
        case .saved(let payment), .deleted(let payment, _, _): payment
        }
    }

    /// Named in the system's Undo alert: "Undo Delete Coffee".
    var actionName: String {
        switch self {
        case .saved(let payment): String(localized: "Add \(payment.displayTitle)")
        case .deleted(let payment, _, _): String(localized: "Delete \(payment.displayTitle)")
        }
    }
}
