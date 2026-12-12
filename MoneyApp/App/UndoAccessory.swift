import SwiftUI

/// Shown in the tab bar's bottom accessory for a few seconds after a save or a delete.
/// Also tells VoiceOver what changed and how much is left today.
struct UndoAccessory: View {
    @Environment(MoneyStore.self) private var store
    @Environment(\.locale) private var locale

    var body: some View {
        HStack {
            Label {
                // What happened may be cut short; the amount never is.
                HStack(spacing: 4) {
                    Text(lead)
                        .lineLimit(1)
                        .truncationMode(.tail)
                    if let amountText {
                        Text(amountText)
                            .fixedSize()
                            .layoutPriority(1)
                    }
                }
                .font(.medeo(15, weight: .medium, relativeTo: .subheadline))
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(Text(message))
            } icon: {
                Image.app(isDelete ? "trash.circle.fill" : "checkmark.circle.fill")
                    .foregroundStyle(isDelete ? Palette.over : Palette.ok)
                    .contentTransition(.symbolEffect(.replace))
            }

            Spacer()

            Button("Undo", action: store.undoLastChange)
                .font(.medeo(15, weight: .semibold, relativeTo: .subheadline))
                .frame(minHeight: Metrics.minTapTarget)
                .accessibilityInputLabels([Text("Undo"), Text("Undo \(store.lastChange?.payment.displayTitle ?? "")")])
        }
        .task(id: store.lastChange) {
            announce()
        }
    }

    private var isDelete: Bool {
        if case .deleted = store.lastChange { true } else { false }
    }

    /// The words before the amount on screen: "Logged Coffee". Saved and Deleted keep
    /// their one-piece wording, which is short enough never to be cut.
    private var lead: String {
        guard let change = store.lastChange else { return "" }
        if case .quickLogged(let payment) = change {
            return AppLanguage.localized("Logged \(store.displayTitle(for: payment, locale: locale))", locale: locale)
        }
        return message
    }

    private var amountText: String? {
        guard case .quickLogged(let payment) = store.lastChange else { return nil }
        return payment.amount.formatted(locale: locale)
    }

    private var message: String {
        guard let change = store.lastChange else { return "" }
        let amount = change.payment.amount.formatted(locale: locale)
        return switch change {
        case .saved: AppLanguage.localized("Saved \(amount)", locale: locale)
        case .quickLogged(let payment): AppLanguage.localized("Logged \(store.displayTitle(for: payment, locale: locale)) \(amount)", locale: locale)
        case .deleted: AppLanguage.localized("Deleted \(amount)", locale: locale)
        }
    }

    /// VoiceOver users can't see the hero number change, so say it.
    private func announce() {
        guard store.lastChange != nil else { return }
        if UserDefaults.standard.bool(forKey: "today.maskBalances") {
            AccessibilityNotification.Announcement(message).post()
            return
        }
        let amount = Money(minorUnits: abs(store.allowance.remainingToday), currencyCode: store.currencyCode).formatted(locale: locale)
        let text = store.allowance.isOver
            ? AppLanguage.localized("\(message). \(amount) over today.", locale: locale)
            : AppLanguage.localized("\(message). \(amount) left today.", locale: locale)
        AccessibilityNotification.Announcement(text).post()
    }
}
