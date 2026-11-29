import SwiftUI

struct TodayPaymentsSection: View {
    let payments: [Payment]
    @Environment(AppRouter.self) private var router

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
