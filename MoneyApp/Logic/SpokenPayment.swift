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

    /// Reuse each unchanged row once, including its identity and manual category.
    /// A revised amount, note, direction or recurrence is a new interpretation.
    static func preservingCategories(from previous: [SpokenPayment], in parsed: [SpokenPayment]) -> [SpokenPayment] {
        var unmatched = previous
        return parsed.map { item in
            guard let index = unmatched.firstIndex(where: {
                $0.note == item.note && $0.minorUnits == item.minorUnits
                    && $0.kind == item.kind && $0.repeats == item.repeats
            }) else { return item }
            return unmatched.remove(at: index)
        }
    }
}
