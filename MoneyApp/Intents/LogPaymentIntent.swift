import AppIntents
import Foundation

/// Log money out from Siri, Shortcuts, Spotlight or the Action button.
/// Accepts a whole sentence too: "coffee 4.50 and taxi 12".
struct LogPaymentIntent: AppIntent {
    static let title: LocalizedStringResource = "Log a payment"
    static let description = IntentDescription("Adds money out, then says what's left for today.")

    @Parameter(title: "What you spent", description: "For example: coffee 4.50, taxi 12")
    var sentence: String

    static var parameterSummary: some ParameterSummary {
        Summary("Log \(\.$sentence)")
    }

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let store = MoneyStore.shared
        guard !store.recoveryRequired else { throw CocoaError(.fileReadUnknown) }
        store.now = .now
        let items = SpokenPaymentParser.parse(sentence, fractionDigits: CurrencyInfo.fractionDigits(for: store.currencyCode))
        guard !items.isEmpty, let cardID = store.cards.first?.id else {
            return .result(dialog: "I didn't catch an amount. Try \"coffee 4.50\".")
        }
        store.saveSpoken(items, cardID: cardID)
        guard store.saveError == nil else { throw CocoaError(.fileWriteUnknown) }
        let left = Money(minorUnits: store.allowance.remainingToday, currencyCode: store.currencyCode)
        let leftText = left.magnitude.formatted()
        let dialog: IntentDialog = left.isNegative
            ? "Saved. You're \(leftText) over today."
            : "Saved. You can still spend \(leftText) today."
        return .result(dialog: dialog)
    }
}
