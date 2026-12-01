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

    static var parameterSummary: some ParameterSummary {
        Summary("Catch \(\.$amount) at \(\.$merchant)")
    }

    @MainActor
    func perform() async throws -> some IntentResult {
        let store = MoneyStore.shared
        guard !store.recoveryRequired else { throw CocoaError(.fileReadUnknown) }
        store.now = .now
        guard amount.isFinite, amount > 0 else { return .result() }
        let money = Money(major: Decimal(amount), currencyCode: store.currencyCode)
        store.catchPayment(amount: money, merchant: merchant.trimmingCharacters(in: .whitespacesAndNewlines))
        guard store.saveError == nil else { throw CocoaError(.fileWriteUnknown) }
        return .result()
    }
}
