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
        let priorCheckItems = store.checkItems
        let priorPlan = store.plan
        let priorBills = store.bills
        guard store.catchPayment(
            amount: capture.amount,
            merchant: capture.merchant ?? String(localized: "Bank alert"),
            source: .bankAlert,
            cardLastFour: capture.cardLastFour,
            persistImmediately: false
        ) else {
            throw CocoaError(.validationMissingMandatoryProperty)
        }
        do {
            try await store.commitInBackground(scheduleSharing: true)
        } catch {
            store.checkItems = priorCheckItems
            store.plan = priorPlan
            store.bills = priorBills
            throw error
        }
        return .result()
    }
}
