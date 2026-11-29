import AppIntents
import SwiftUI

struct TodayPaymentsSection: View {
    let payments: [Payment]
    @Environment(AppRouter.self) private var router
    @Environment(MoneyStore.self) private var store

    var body: some View {
        VStack(alignment: .leading, spacing: Metrics.rowSpacing) {
            SectionHeader(title: "Today's payments")

            VStack(spacing: 0) {
                if payments.isEmpty {
                    ContentUnavailableView {
                        Label("No payments yet", systemImage: "sparkles")
                    } description: {
                        Text("Add your first one.")
                    } actions: {
                        Button("Add payment", action: router.presentAdd)
                            .buttonStyle(.glassProminent)
                    }
                    .padding(.vertical, 8)
                } else {
                    ForEach(payments) { payment in
                        PaymentRow(payment: payment)
                            .padding(.horizontal)
                            .padding(.vertical, 10)
                            .background(Palette.bone)
                            .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                                Button("Delete", systemImage: "trash", role: .destructive) {
                                    withAnimation(.appSmooth) { store.delete(payment) }
                                }
                            }
                            .swipeActions(edge: .leading) {
                                Button("Copy", systemImage: "plus.square.on.square") { store.duplicate(payment) }
                                    .tint(Palette.violetText)
                            }
                            .appEntityIdentifier(EntityIdentifier(for: PaymentEntity.self, identifier: payment.id))
                        if payment.id != payments.last?.id {
                            Divider().padding(.leading, 60)
                        }
                    }
                }
            }
            .background(Palette.bone, in: .rect(cornerRadius: Metrics.cardRadius))
        }
    }
}
