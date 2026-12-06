import SwiftUI

/// Shown in the tab bar's bottom accessory for a few seconds after a save or a delete.
/// Also tells VoiceOver what changed and how much is left today.
struct UndoAccessory: View {
    @Environment(MoneyStore.self) private var store
    @Environment(\.locale) private var locale

    var body: some View {
        HStack {
            Label {
                Text(message)
                    .font(.medeo(15, weight: .medium, relativeTo: .subheadline))
                    .lineLimit(1)
            } icon: {
                Image.app(isDelete ? "trash.circle.fill" : "checkmark.circle.fill")
                    .foregroundStyle(isDelete ? Palette.over : Palette.ok)
                    .contentTransition(.symbolEffect(.replace))
            }

            Spacer()

            Button("Undo", action: store.undoLastChange)
                .font(.medeo(15, weight: .semibold, relativeTo: .subheadline))
                .accessibilityInputLabels([Text("Undo"), Text("Undo \(store.lastChange?.payment.displayTitle ?? "")")])
        }
        .padding(.horizontal)
        .task(id: store.lastChange) {
            announce()
        }
    }

    private var isDelete: Bool {
        if case .deleted = store.lastChange { true } else { false }
    }

    private var message: String {
        guard let change = store.lastChange else { return "" }
        let amount = change.payment.amount.formatted(locale: locale)
        return switch change {
        case .saved: String(localized: "Saved \(amount)")
        case .quickLogged(let payment): String(localized: "Logged \(store.displayTitle(for: payment)) \(amount)")
        case .deleted: String(localized: "Deleted \(amount)")
        }
    }

    /// VoiceOver users can't see the hero number change, so say it.
    private func announce() {
        guard store.lastChange != nil else { return }
        let left = Money(minorUnits: store.allowance.remainingToday, currencyCode: store.currencyCode).formatted(locale: locale)
        let text = String(localized: "\(message). \(left) left today.")
        AccessibilityNotification.Announcement(text).post()
    }
}
