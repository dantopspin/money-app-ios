import SwiftUI

/// Under a raised card: what's on it now, then its payments, newest first.
struct WalletCardPayments: View {
    let card: Card
    @Environment(MoneyStore.self) private var store
    @Environment(\.locale) private var locale

    var body: some View {
        let payments = recentPayments

        ScrollView {
            VStack(alignment: .leading, spacing: Metrics.rowSpacing) {
                HStack(alignment: .firstTextBaseline) {
                    Text("Payments")
                        .font(.sectionTitle)
                        .foregroundStyle(Palette.ink)
                    Spacer()
                    Text("^[\(payments.count) payment](inflect: true)")
                        .font(.rowDetail)
                        .foregroundStyle(Palette.iron)
                }

                GroupedCard {
                    ForEach(payments) { payment in
                        PaymentRow(payment: payment)
                            .padding(.horizontal)
                    }
                } empty: {
                    ContentUnavailableView {
                        Label("No payments on \(card.name) yet", systemImage: "creditcard")
                    } description: {
                        Text("Payments you add with this card show up here.")
                    }
                    .padding(.vertical, 8)
                }
            }
            .padding(.horizontal)
            .padding(.bottom, Metrics.sectionSpacing)
        }
        .scrollIndicators(.hidden)
    }

    private var recentPayments: [Payment] {
        store.payments
            .filter { $0.cardID == card.id }
            .sorted { $0.date > $1.date }
            .prefix(50)
            .map(\.self)
    }
}
