import AppIntents
import SwiftUI

struct TodayPaymentsSection: View {
    let payments: [Payment]
    var isMasked = false
    @Environment(MoneyStore.self) private var store

    var body: some View {
        VStack(alignment: .leading, spacing: Metrics.rowSpacing) {
            SectionHeader(title: "Today's payments")

            GroupedCard {
                ForEach(payments) { payment in
                    PaymentRow(payment: payment, isMasked: isMasked)
                        .padding(.horizontal, Metrics.groupedHorizontal)
                        .padding(.vertical, Metrics.groupedRowVertical)
                        .background(Palette.paper)
                        .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                            Button(role: .destructive) {
                                withAnimation(.appSmooth) { store.delete(payment) }
                            } label: {
                                Label { Text("Delete") } icon: { Image.app("trash") }
                            }
                        }
                        .swipeActions(edge: .leading) {
                            Button("Copy", systemImage: "plus.square.on.square") { store.duplicate(payment) }
                                .tint(Palette.violetText)
                        }
                        .appEntityIdentifier(EntityIdentifier(for: PaymentEntity.self, identifier: payment.id))
                        // A new payment rises into place inside the save's animation.
                        .transition(.appRise)
                }
            } empty: {
                ContentUnavailableView {
                    Label { Text("No payments yet") } icon: { Image.app("sparkles") }
                } description: {
                    Text("Tap + to add your first one.")
                }
                .padding(.horizontal, Metrics.groupedHorizontal)
                .padding(.vertical, Metrics.groupedRowVertical)
            }
        }
    }
}
