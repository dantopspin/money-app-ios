import Foundation

/// One payment understood from speech or a typed sentence.
struct SpokenPayment: Identifiable, Hashable, Sendable {
    let id: UUID
    var note: String
    var minorUnits: Int
    var kind: Payment.Kind
    var category: SpendCategory
    /// Set for "every month" and friends: also saved as a bill.
    var repeats: Bill.Repeat?

    init(id: UUID = UUID(), note: String, minorUnits: Int, kind: Payment.Kind, category: SpendCategory, repeats: Bill.Repeat?) {
        self.id = id
        self.note = note
        self.minorUnits = minorUnits
        self.kind = kind
        self.category = category
        self.repeats = repeats
    }
}
