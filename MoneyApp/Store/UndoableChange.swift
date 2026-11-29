import Foundation

/// The one change Undo can reverse: a payment just saved, or one just deleted.
enum UndoableChange: Equatable, Sendable {
    case saved(Payment)
    /// Keeps the linked bill's paid date so Undo can mark it paid again.
    case deleted(Payment, billPaidOn: Date?)

    var payment: Payment {
        switch self {
        case .saved(let payment), .deleted(let payment, _): payment
        }
    }

    /// Named in the system's Undo alert: "Undo Delete Coffee".
    var actionName: String {
        switch self {
        case .saved(let payment): String(localized: "Add \(payment.displayTitle)")
        case .deleted(let payment, _): String(localized: "Delete \(payment.displayTitle)")
        }
    }
}
