import Foundation

/// One payment read from a bank or app export, before it's saved.
struct ImportedRow: Identifiable, Hashable, Sendable {
    let id = UUID()
    var date: Date
    /// Always positive; `isMoneyIn` carries the direction.
    var minorUnits: Int
    var isMoneyIn: Bool
    var note: String
    var category: SpendCategory
    /// Explicit source currency, if provided by the file. Otherwise use the import default.
    var currencyCode: String? = nil
}
