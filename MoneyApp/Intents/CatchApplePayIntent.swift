import AppIntents
import Foundation
import SwiftUI

/// For the Shortcuts "Transaction" automation (Wallet → When I tap any card):
/// pass the Amount and Merchant, and the payment slides into the Check list
/// (or asks for native system confirmation when the opt-in immediate review
/// prototype is enabled and privacy/eligibility rules allow it).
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

    enum ConfirmationOutcome: Sendable {
        case confirmed
        case cancelled
        case presentationUnavailable
        case failed(Error)
    }

    enum ExecutionOutcome: Equatable, Sendable {
        case loggedImmediately(Payment.ID)
        case deduplicatedImmediate
        case queuedForCheckList
        case cancelled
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

    /// Classifies errors thrown by `AppIntent.requestConfirmation` so explicit
    /// user cancellation never falls back to silent logging and arbitrary errors
    /// are never treated as consent.
    static func classifyConfirmationError(_ error: Error) -> ConfirmationOutcome {
        if error is CancellationError { return .cancelled }
        let nsError = error as NSError
        if nsError.domain == NSCocoaErrorDomain && nsError.code == NSUserCancelledError {
            return .cancelled
        }
        let lowerDesc = String(describing: error).lowercased()
        if lowerDesc.contains("usercancelled") || lowerDesc.contains("user cancelled") || lowerDesc.contains("cancel") {
            return .cancelled
        }
        if lowerDesc.contains("unsupported") || lowerDesc.contains("notavailable") || lowerDesc.contains("no interface") || lowerDesc.contains("cannot present") {
            return .presentationUnavailable
        }
        return .failed(error)
    }

    nonisolated private func presentConfirmation(
        proposal: MoneyStore.ApplePayProposal,
        categoryName: String,
        locale: Locale
    ) async -> ConfirmationOutcome {
        do {
            let formattedAmount = proposal.amount.formatted(locale: locale)
            let target = proposal.merchant.isEmpty ? categoryName : proposal.merchant
            try await requestConfirmation(
                actionName: .add,
                dialog: IntentDialog("Log \(formattedAmount) at \(target)?"),
                showDialogAsPrompt: false
            ) {
                ApplePayConfirmationSnippet(
                    amount: proposal.amount,
                    merchant: proposal.merchant,
                    categoryName: categoryName,
                    accountName: proposal.suggestedCardName,
                    captureDate: proposal.captureDate,
                    locale: locale
                )
            }
            return .confirmed
        } catch {
            return Self.classifyConfirmationError(error)
        }
    }

    @MainActor
    func perform() async throws -> some IntentResult {
        let store = MoneyStore.shared
        let defaults = UserDefaults.standard
        _ = try await Self.execute(
            amount: amount,
            merchant: merchant,
            currencyCode: currencyCode,
            store: store,
            defaults: defaults,
            captureDate: .now,
            hasFinishedOnboarding: { defaults.bool(forKey: "hasFinishedOnboarding") },
            isPro: { await PurchaseManager.hasActiveProEntitlement() },
            isAppLocked: { AppLock.shared.isLocked },
            isBalanceMasked: { defaults.bool(forKey: "today.maskBalances") },
            confirmPrompt: { proposal, categoryName, locale in
                await self.presentConfirmation(proposal: proposal, categoryName: categoryName, locale: locale)
            }
        )
        return .result()
    }

    /// Testable end-to-end execution boundary shared by live `perform()` and unit tests.
    @MainActor
    static func execute(
        amount: Double,
        merchant: String,
        currencyCode: String?,
        store: MoneyStore,
        defaults: UserDefaults = .standard,
        captureDate: Date = .now,
        prototypeSupported: Bool? = nil,
        hasFinishedOnboarding: @MainActor () -> Bool = { UserDefaults.standard.bool(forKey: "hasFinishedOnboarding") },
        isPro: @MainActor () async -> Bool = { await PurchaseManager.hasActiveProEntitlement() },
        isAppLocked: @MainActor () -> Bool = { AppLock.shared.isLocked },
        isBalanceMasked: @MainActor () -> Bool = { UserDefaults.standard.bool(forKey: "today.maskBalances") },
        confirmPrompt: @MainActor (MoneyStore.ApplePayProposal, String, Locale) async -> ConfirmationOutcome
    ) async throws -> ExecutionOutcome {
        try await Self.authorizeCapture(lookup: isPro)
        guard !store.isWriteBlocked else { throw CocoaError(.fileWriteUnknown) }
        guard Self.isReady(in: store, hasFinishedOnboarding: hasFinishedOnboarding()) else {
            throw CocoaError(.featureUnsupported)
        }
        // Refresh the calendar and derived limit, then pin the capture's own instant.
        store.refreshTransactionClock()
        store.now = captureDate
        store.rollCyclesIfNeeded()

        guard amount.isFinite, amount > 0 else {
            throw CocoaError(.validationMissingMandatoryProperty)
        }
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
        guard let money = Money.checked(major: decimal, currencyCode: code), money.minorUnits > 0 else {
            throw CocoaError(.validationMissingMandatoryProperty)
        }
        let cleanedMerchant = merchant.trimmingCharacters(in: .whitespacesAndNewlines)

        let mode = ApplePayReviewMode.effectiveMode(
            defaults: defaults,
            isAppLocked: isAppLocked(),
            isBalanceMasked: isBalanceMasked(),
            prototypeSupported: prototypeSupported
        )

        if mode == .reviewImmediately,
           let proposal = store.proposeApplePayCapture(amount: money, merchant: cleanedMerchant, at: captureDate),
           proposal.canConfirmImmediately {
            let locale = AppLanguage.activeEffectiveLocale(defaults: defaults)
            let categoryName = store.categoryName(proposal.suggestedCategory, locale: locale)
            let confirmation = await confirmPrompt(proposal, categoryName, locale)

            switch confirmation {
            case .cancelled:
                // Explicit user cancellation must not mutate financial state.
                return .cancelled
            case .failed(let error):
                throw error
            case .presentationUnavailable:
                // Revalidate authorization & readiness before silent Check list fallback.
                try await Self.authorizeCapture(lookup: isPro)
                guard !store.isWriteBlocked else { throw CocoaError(.fileWriteUnknown) }
                guard Self.isReady(in: store, hasFinishedOnboarding: hasFinishedOnboarding()) else {
                    throw CocoaError(.featureUnsupported)
                }
                return try queueSilently(money: money, merchant: cleanedMerchant, captureDate: captureDate, store: store)
            case .confirmed:
                // Revalidate Pro, readiness, lock/masking, account eligibility, and duplicate status after await.
                try await Self.authorizeCapture(lookup: isPro)
                guard !store.isWriteBlocked else { throw CocoaError(.fileWriteUnknown) }
                guard Self.isReady(in: store, hasFinishedOnboarding: hasFinishedOnboarding()) else {
                    throw CocoaError(.featureUnsupported)
                }
                if isAppLocked() || isBalanceMasked() {
                    return try queueSilently(money: money, merchant: cleanedMerchant, captureDate: captureDate, store: store)
                }
                switch store.commitImmediateApplePay(proposal: proposal) {
                case .committed(let paymentID):
                    return .loggedImmediately(paymentID)
                case .alreadyRecorded:
                    return .deduplicatedImmediate
                case .ineligible:
                    return try queueSilently(money: money, merchant: cleanedMerchant, captureDate: captureDate, store: store)
                case .writeFailed:
                    throw CocoaError(.fileWriteUnknown)
                }
            }
        }

        return try queueSilently(money: money, merchant: cleanedMerchant, captureDate: captureDate, store: store)
    }

    @MainActor
    private static func queueSilently(
        money: Money,
        merchant: String,
        captureDate: Date,
        store: MoneyStore
    ) throws -> ExecutionOutcome {
        let priorCheckItems = store.checkItems
        let priorPlan = store.plan
        let priorBills = store.bills
        guard store.catchPayment(
            amount: money,
            merchant: merchant,
            at: captureDate,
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
        return .queuedForCheckList
    }
}
