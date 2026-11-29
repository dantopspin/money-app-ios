import SwiftUI

/// Card, date and note on one compact row so the keypad keeps its space.
struct PaymentDetailsRow: View {
    @Bindable var model: AddPaymentModel
    @Environment(MoneyStore.self) private var store
    @State private var isNewCardPresented = false

    var body: some View {
        HStack(spacing: 8) {
            Menu {
                Picker("Card", selection: $model.cardID) {
                    ForEach(store.cards) { card in
                        Text(card.name).tag(Optional(card.id))
                    }
                }
                Divider()
                Button("New card", systemImage: "plus") { isNewCardPresented = true }
            } label: {
                // 44 pt pill: 19.5 pt line + 12.25 pt above and below.
                PillLabel(verbatim: selectedCardName, systemImage: "creditcard", weight: .regular, vertical: 12.25)
                    .background(Palette.bone, in: .capsule)
            }
            .tint(Palette.ink)

            DatePicker("Date", selection: $model.date, displayedComponents: [.date])
                .labelsHidden()

            TextField("Note", text: $model.note)
                .font(.rowDetail)
                .submitLabel(.done)
                .padding(.horizontal, PillLabel.textInset(height: Metrics.minTapTarget))
                .frame(minHeight: Metrics.minTapTarget)
                .background(Palette.bone, in: .capsule)
        }
        .sheet(isPresented: $isNewCardPresented) {
            CardEditorSheet(defaultCurrency: store.currencyCode) { card in
                model.cardID = card.id
            }
        }
    }

    private var selectedCardName: String {
        model.cardID.flatMap { store.card(id: $0)?.name } ?? String(localized: "Card")
    }
}
