import AppIntents
import Foundation

/// For the Shortcuts "Transaction" automation (Wallet → When I tap any card):
/// pass the Amount and Merchant, and the payment slides into the Check list.
/// Runs silently, so the automation doesn't interrupt the person at the till.
struct CatchApplePayIntent: AppIntent {
    static let title: LocalizedStringResource = "Catch an Apple Pay payment"
    static let description = IntentDescription("Koppi Pro: puts a card payment in the Check list to confirm later. Set up a Wallet transaction automation.")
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
    static func authorizeCapture(lookup: @MainActor () async -> Bool = { await PurchaseManager.hasActiveProEntitlement() }) async throws {
        try await PurchaseManager.requireActivePro(lookup: lookup)
    }

    @MainActor
    static func isReady(
        in store: MoneyStore,
        hasFinishedOnboarding: Bool = UserDefaults.standard.bool(forKey: "hasFinishedOnboarding")
    ) -> Bool {
        hasFinishedOnboarding && !store.isWriteBlocked && !store.cards.isEmpty
    }

    @MainActor
    func perform() async throws -> some IntentResult {
        try await Self.authorizeCapture()
        let store = MoneyStore.shared
        guard !store.isWriteBlocked else { throw CocoaError(.fileWriteUnknown) }
        guard Self.isReady(in: store) else { throw CocoaError(.featureUnsupported) }
        store.now = .now
        store.rollCyclesIfNeeded()
        guard amount.isFinite, amount > 0 else { throw CocoaError(.validationMissingMandatoryProperty) }
        // Via a string: Decimal(someDouble) carries the binary artefacts of 4.50
        // straight into a money amount.
        let decimal = Decimal(string: String(amount)) ?? Decimal(amount)
        let typed = currencyCode?.trimmingCharacters(in: .whitespaces).uppercased()
        if let typed, !typed.isEmpty, !Locale.commonISOCurrencyCodes.contains(typed) {
            throw CocoaError(.validationMissingMandatoryProperty)
        }
        let code = (typed?.isEmpty == false ? typed : nil)
            ?? store.defaultCard?.currencyCode
            ?? store.currencyCode
        let priorCheckItems = store.checkItems
        let priorPlan = store.plan
        let priorBills = store.bills
        guard let money = Money.checked(major: decimal, currencyCode: code), money.minorUnits > 0,
              store.catchPayment(
                amount: money,
                merchant: merchant.trimmingCharacters(in: .whitespacesAndNewlines),
                persistImmediately: false
              )
        else { throw CocoaError(.validationMissingMandatoryProperty) }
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
