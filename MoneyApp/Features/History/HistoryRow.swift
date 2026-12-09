import AppIntents
import SwiftUI

/// Tap: edit. Swipe left: delete. Swipe right: copy. Long press: menu.
struct HistoryRow: View {
    let payment: Payment
    let edit: @MainActor () -> Void
    let copy: @MainActor () -> Void
    let delete: @MainActor () -> Void

    @Environment(MoneyStore.self) private var store
    @AppStorage("today.maskBalances") private var maskBalances = false
    @State private var favoriteEditor: FavoritePayment?

    private var canDelete: Bool { payment.addedBy == nil }

    var body: some View {
        Button(action: edit) {
            PaymentRow(payment: payment)
        }
        .tint(Palette.ink)
        .swipeActions(edge: .trailing, allowsFullSwipe: true) {
            if canDelete {
                Button(role: .destructive, action: delete) { Label { Text("Delete") } icon: { Image.app("trash") } }
            }
        }
        .swipeActions(edge: .leading) {
            Button("Copy", systemImage: "plus.square.on.square", action: copy)
                .tint(Palette.violetText)
        }
        .appEntityIdentifier(EntityIdentifier(for: PaymentEntity.self, identifier: payment.id))
        .contextMenu {
            Button("Edit", systemImage: "pencil", action: edit)
            Button("Copy", systemImage: "plus.square.on.square", action: copy)
            if !maskBalances, FavoritePayment.canSave(payment), !store.sharing.isActive, !store.isWriteBlocked {
                Button {
                    favoriteEditor = store.favorite(for: payment) ?? FavoritePayment(note: payment.note, amount: payment.amount, category: payment.category)
                } label: {
                    Label { Text(store.favorite(for: payment) == nil ? LocalizedStringKey("Save as favorite") : LocalizedStringKey("Edit favorite")) } icon: { Image.app("star") }
                }
            }
            if canDelete {
                Divider()
                Button(role: .destructive, action: delete) { Label { Text("Delete") } icon: { Image.app("trash") } }
            }
        } preview: {
            PaymentRow(payment: payment)
                .padding()
                .frame(width: 340)
        }
        .sheet(item: $favoriteEditor) { favorite in
            FavoritePaymentEditor(favorite: favorite)
        }
    }
}
