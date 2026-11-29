import SwiftUI

/// Shown in the tab bar's bottom accessory for a few seconds after a save.
struct UndoAccessory: View {
    @Environment(MoneyStore.self) private var store
    @Environment(\.locale) private var locale

    var body: some View {
        HStack {
            Label {
                Text(savedText)
                    .font(.medeo(15, weight: .medium, relativeTo: .subheadline))
                    .lineLimit(1)
            } icon: {
                Image(systemName: "checkmark.circle.fill")
                    .foregroundStyle(Palette.ok)
            }

            Spacer()

            Button("Undo", action: store.undoLastSave)
                .font(.medeo(15, weight: .semibold, relativeTo: .subheadline))
        }
        .padding(.horizontal)
    }

    private var savedText: String {
        guard let payment = store.undoablePayment else { return "" }
        let amount = payment.amount.formatted(locale: locale)
        return String(localized: "Saved \(amount)")
    }
}
