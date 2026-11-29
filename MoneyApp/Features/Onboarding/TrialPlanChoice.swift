import Foundation

enum TrialPlanChoice: String, ChoiceOption {
    case yearly, monthly

    var id: Self { self }

    /// [PRICE] stays until StoreKit products are set up.
    var title: LocalizedStringResource {
        switch self {
        case .yearly: "Yearly · [PRICE] a year"
        case .monthly: "Monthly · [PRICE] a month"
        }
    }

    var systemImage: String {
        switch self {
        case .yearly: "calendar"
        case .monthly: "calendar.circle"
        }
    }
}
