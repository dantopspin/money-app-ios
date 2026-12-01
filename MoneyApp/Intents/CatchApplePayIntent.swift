import AppIntents
import Foundation

/// For the Shortcuts "Transaction" automation (Wallet → When I tap any card):
/// pass the Amount and Merchant, and the payment slides into the Check list.
/// Runs silently, so the automation doesn't interrupt the person at the till.
struct CatchApplePayIntent: AppIntent {
    static let title: LocalizedStringResource = "Catch an Apple Pay payment"
    static let description = IntentDescription("Puts a card payment in the Check list to confirm later. Use it in a Wallet transaction automation.")
    static let isDiscoverable = true

    @Parameter(title: "Amount")
    var amount: Double

    @Parameter(title: "Merchant")
    var merchant: String

    /// Wallet knows what the payment was in. Without it a tap abroad would be
    /// logged at face value in the card's own currency: 8 euros as 8 pounds.
    @Parameter(title: "Currency code", description: "For example EUR. Leave empty for the card's own currency.")
    var currencyCode: String?

    static var parameterSummary: some ParameterSummary {
        Summary("Catch \(\.$amount) at \(\.$merchant)") {
            \.$currencyCode
        }
    }

    @MainActor
    func perform() async throws -> some IntentResult {
        let store = MoneyStore.shared
        store.now = .now
        guard amount.isFinite, amount > 0 else { return .result() }
        // Via a string: Decimal(someDouble) carries the binary artefacts of 4.50
        // straight into a money amount.
        let decimal = Decimal(string: String(amount)) ?? Decimal(amount)
        let typed = currencyCode?.trimmingCharacters(in: .whitespaces).uppercased()
        let code = (typed?.count == 3 ? typed : nil)
            ?? store.defaultCard?.currencyCode
            ?? store.currencyCode
        let money = Money(major: decimal, currencyCode: code)
        store.catchPayment(amount: money, merchant: merchant.trimmingCharacters(in: .whitespacesAndNewlines))
        return .result()
    }
}
