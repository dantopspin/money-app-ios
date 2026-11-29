import AppIntents
import SwiftUI

/// Tap: edit. Swipe left: delete. Swipe right: copy. Long press: menu.
struct HistoryRow: View {
    let payment: Payment
    let edit: @MainActor () -> Void
    let copy: @MainActor () -> Void
    let delete: @MainActor () -> Void

    var body: some View {
        Button(action: edit) {
            PaymentRow(payment: payment)
        }
        .tint(Palette.ink)
        .swipeActions(edge: .trailing, allowsFullSwipe: true) {
            Button("Delete", systemImage: "trash", role: .destructive, action: delete)
        }
        .swipeActions(edge: .leading) {
            Button("Copy", systemImage: "plus.square.on.square", action: copy)
                .tint(Palette.violetText)
        }
        .appEntityIdentifier(EntityIdentifier(for: PaymentEntity.self, identifier: payment.id))
        .contextMenu {
            Button("Edit", systemImage: "pencil", action: edit)
            Button("Copy", systemImage: "plus.square.on.square", action: copy)
            Divider()
            Button("Delete", systemImage: "trash", role: .destructive, action: delete)
        } preview: {
            PaymentRow(payment: payment)
                .padding()
                .frame(width: 340)
        }
    }
}
