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
        try await Self.execute(message: message, store: MoneyStore.shared)
        return .result()
    }

    @MainActor
    static func execute(
        message: String,
        store: MoneyStore,
        hasFinishedOnboarding: Bool = UserDefaults.standard.bool(forKey: "hasFinishedOnboarding"),
        isPro: @MainActor () async -> Bool = { await PurchaseManager.hasActiveProEntitlement() }
    ) async throws {
        try await CatchApplePayIntent.authorizeCapture(lookup: isPro)
        guard CatchApplePayIntent.isReady(in: store, hasFinishedOnboarding: hasFinishedOnboarding),
              let capture = BankAlertParser.parse(message) else {
            throw CocoaError(.validationMissingMandatoryProperty)
        }
        let priorCheckItems = store.checkItems
        let priorPlan = store.plan
        let priorBills = store.bills
        guard store.catchPayment(
            amount: capture.amount,
            merchant: capture.merchant ?? AppLanguage.localized("Bank alert"),
            source: .bankAlert,
            cardLastFour: capture.cardLastFour,
            persistImmediately: false
        ) else {
            throw CocoaError(.validationMissingMandatoryProperty)
        }
        do {
            // Keep mutation, durable write and rollback in one actor turn.
            try store.commitDurably()
        } catch {
            store.checkItems = priorCheckItems
            store.plan = priorPlan
            store.bills = priorBills
            throw error
        }
    }
}
