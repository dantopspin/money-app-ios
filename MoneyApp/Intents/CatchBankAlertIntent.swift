import AppIntents
import Foundation

struct CatchBankAlertIntent: AppIntent {
    static let title: LocalizedStringResource = "Catch a bank alert"
    static let description = IntentDescription("Koppi Pro: reviews a supported outgoing bank message on this device and adds a payment to your Check list.")
    static let isDiscoverable = true

    @Parameter(title: "Message text")
    var message: String

    @MainActor
    func perform() async throws -> some IntentResult {
        try await CatchApplePayIntent.authorizeCapture()
        let store = MoneyStore.shared
        guard CatchApplePayIntent.isReady(in: store),
              let capture = BankAlertParser.parse(message) else {
            throw CocoaError(.validationMissingMandatoryProperty)
        }
        guard store.catchPayment(
            amount: capture.amount,
            merchant: capture.merchant ?? String(localized: "Bank alert"),
            source: .bankAlert,
            cardLastFour: capture.cardLastFour
        ) else {
            throw CocoaError(.validationMissingMandatoryProperty)
        }
        try await store.commitInBackground(scheduleSharing: true)
        return .result()
    }
}
