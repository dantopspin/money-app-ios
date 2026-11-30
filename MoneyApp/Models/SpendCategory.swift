import Foundation

/// "What for": what money was spent on. Plain words from the spec glossary.
enum SpendCategory: String, CaseIterable, Codable, Hashable, Identifiable, Sendable {
    case groceries
    case eatingOut
    case transport
    case home
    case bills
    case fun
    case health
    case shopping
    case income
    case other
    // Added later, so they go last: charts pick patterns by position.
    case refund
    case gift

    var id: Self { self }

    var title: LocalizedStringResource {
        switch self {
        case .groceries: "Food shop"
        case .eatingOut: "Eating out"
        case .transport: "Getting around"
        case .home: "Home"
        case .bills: "Bills"
        case .fun: "Fun"
        case .health: "Health"
        case .shopping: "Shopping"
        case .income: "Pay"
        case .other: "Other"
        case .refund: "Refund"
        case .gift: "Gift"
        }
    }

    var systemImage: String {
        switch self {
        case .groceries: "basket"
        case .eatingOut: "fork.knife"
        case .transport: "tram"
        case .home: "house"
        case .bills: "doc.text"
        case .fun: "ticket"
        case .health: "heart"
        case .shopping: "bag"
        case .income: "arrow.down.left"
        case .other: "square.grid.2x2"
        case .refund: "arrow.uturn.backward"
        case .gift: "gift"
        }
    }

    /// Categories offered when adding money out.
    /// Categories offered when adding money in. Pay is the default.
    static let incoming: [SpendCategory] = [.income, .refund, .gift, .other]

    static let spending: [SpendCategory] = [.groceries, .eatingOut, .transport, .shopping, .fun, .home, .health, .bills, .other]
}
