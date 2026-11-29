import Foundation

struct CategoryLimit: Identifiable, Hashable {
    let category: SpendCategory
    let limit: Int
    let spent: Int
    let currencyCode: String

    var id: SpendCategory { category }

    var fraction: Double {
        guard limit > 0 else { return 0 }
        return Double(spent) / Double(limit)
    }

    /// One warning when a limit hits 90%.
    var isNearLimit: Bool { fraction >= 0.9 }
}
