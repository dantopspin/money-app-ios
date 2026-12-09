import Foundation

/// A payment the app caught (Apple Pay, bank alert, voice, photo, file)
/// that waits in the Check list until confirmed.
struct CheckItem: Identifiable, Hashable, Codable, Sendable {
    enum Source: String, Codable, Hashable, Sendable {
        case applePay, bankAlert, voice, photo, file

        var title: LocalizedStringResource {
            switch self {
            case .applePay: "Apple Pay"
            case .bankAlert: "Bank alert"
            case .voice: "Said it"
            case .photo: "Receipt photo"
            case .file: "File"
            }
        }

        var systemImage: String {
            switch self {
            case .applePay: "wave.3.right"
            case .bankAlert: "bell"
            case .voice: "waveform"
            case .photo: "camera"
            case .file: "doc"
            }
        }
    }

    /// Becomes the payment's id once confirmed.
    let id: UUID
    var amount: Money
    var merchant: String
    var source: Source
    var suggestedCategory: SpendCategory
    var suggestedCardID: Card.ID
    var date: Date
    var isMaybeDuplicate: Bool
    /// True when multiple accounts matched the currency and the user must pick one explicitly.
    var needsCardSelection: Bool? = nil

    init(
        id: UUID = UUID(),
        amount: Money,
        merchant: String,
        source: Source,
        suggestedCategory: SpendCategory,
        suggestedCardID: Card.ID,
        date: Date,
        isMaybeDuplicate: Bool = false,
        needsCardSelection: Bool? = nil
    ) {
        self.id = id
        self.amount = amount
        self.merchant = merchant
        self.source = source
        self.suggestedCategory = suggestedCategory
        self.suggestedCardID = suggestedCardID
        self.date = date
        self.isMaybeDuplicate = isMaybeDuplicate
        self.needsCardSelection = needsCardSelection
    }

    var asPayment: Payment {
        Payment(id: id, amount: amount, category: suggestedCategory, cardID: suggestedCardID, note: merchant, date: date)
    }
}
