import Foundation

enum PayRhythm: String, CaseIterable, Identifiable {
    case monthly, everyTwoWeeks, weekly, changes

    var id: Self { self }

    var title: LocalizedStringResource {
        switch self {
        case .monthly: "Monthly"
        case .everyTwoWeeks: "2 weeks"
        case .weekly: "Weekly"
        case .changes: "Varies"
        }
    }

    var defaultDaysToPayday: Int {
        switch self {
        case .monthly, .changes: 30
        case .everyTwoWeeks: 14
        case .weekly: 7
        }
    }
}

enum BillPreset: String, CaseIterable, Identifiable {
    case rent, phone, internet, utilities, gym, loan, streaming

    var id: Self { self }

    var title: LocalizedStringResource {
        switch self {
        case .rent: "Rent"
        case .phone: "Phone"
        case .internet: "Internet"
        case .utilities: "Utilities"
        case .gym: "Gym"
        case .loan: "Loan"
        case .streaming: "Streaming"
        }
    }

    var systemImage: String {
        switch self {
        case .rent: "house"
        case .phone: "iphone"
        case .internet: "wifi"
        case .utilities: "bolt"
        case .gym: "figure.run"
        case .loan: "banknote"
        case .streaming: "play.tv"
        }
    }

    /// Where the due date starts before the person changes it.
    var dueOffsetDays: Int {
        switch self {
        case .rent: 1
        case .phone: 7
        case .internet: 11
        case .utilities: 5
        case .gym: 9
        case .loan: 10
        case .streaming: 12
        }
    }
}

/// A bill added during onboarding. The amount is typed in: nothing is guessed.
struct BillDraft: Identifiable, Hashable {
    let id: UUID
    var preset: BillPreset
    var amount: Int
    var dueDate: Date
}

/// Card names offered on the card step, picked by the phone's region.
/// Plain text shortcuts: no logos and no connection to the bank.
struct BankSuggestion: Hashable, Identifiable {
    let name: String
    let tint: Card.Tint

    var id: String { name }

    static func suggestions(for region: Locale.Region?) -> [BankSuggestion] {
        let banks: [BankSuggestion] = switch region?.identifier ?? "" {
        case "KZ":
            [.init(name: "Kaspi Gold", tint: .berry), .init(name: "Halyk", tint: .mint), .init(name: "Jusan", tint: .sun), .init(name: "Freedom", tint: .ocean)]
        case "RU":
            [.init(name: "Sber", tint: .mint), .init(name: "T-Bank", tint: .sun), .init(name: "Alfa", tint: .berry)]
        case "GB":
            [.init(name: "Monzo", tint: .berry), .init(name: "Revolut", tint: .ink), .init(name: "Barclays", tint: .ocean)]
        case "US":
            [.init(name: "Chase", tint: .ocean), .init(name: "Bank of America", tint: .berry), .init(name: "Wells Fargo", tint: .sun)]
        default:
            [.init(name: String(localized: "Main card"), tint: .violet), .init(name: String(localized: "Savings"), tint: .mint)]
        }
        return banks + [.init(name: String(localized: "Cash"), tint: .bone)]
    }
}

/// Tap-to-try payments on the first-payment step, sized to the person's own daily number.
struct ExamplePayment: Identifiable, Hashable {
    let id: Int
    let note: String
    let category: SpendCategory
    let amount: Int
}
