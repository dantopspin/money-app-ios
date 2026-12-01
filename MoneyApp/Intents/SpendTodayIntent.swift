import AppIntents
import Foundation

/// "Hey Siri, how much can I spend today in Money?"
struct SpendTodayIntent: AppIntent {
    static let title: LocalizedStringResource = "How much can I spend today"
    static let description = IntentDescription("Says today's bill-aware daily number.")

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog & ReturnsValue<String> {
        let store = MoneyStore.shared
        guard !store.recoveryRequired else { throw CocoaError(.fileReadUnknown) }
        store.now = .now
        let allowance = store.allowance
        let amount = Money(minorUnits: abs(allowance.remainingToday), currencyCode: store.currencyCode).formatted()
        let dialog: IntentDialog = allowance.isOver
            ? "You're \(amount) over today."
            : "You can spend \(amount) today."
        return .result(value: amount, dialog: dialog)
    }
}
