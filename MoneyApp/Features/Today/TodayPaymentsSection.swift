import AppIntents
import SwiftUI

struct TodayPaymentsSection: View {
    let payments: [Payment]
    var isMasked = false
    var onEdit: ((Payment) -> Void)? = nil
    @Environment(MoneyStore.self) private var store
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var deletedCount = 0

    var body: some View {
        VStack(alignment: .leading, spacing: Metrics.rowSpacing) {
            SectionHeader(title: "Today's payments")

            GroupedCard {
                ForEach(payments) { payment in
                    HistoryRow(
                        payment: payment,
                        isMasked: isMasked,
                        edit: { if !isMasked { onEdit?(payment) } },
                        copy: { if !isMasked { store.duplicate(payment) } },
                        delete: { delete(payment) }
                    )
                    .padding(.horizontal, Metrics.groupedHorizontal)
                    .padding(.vertical, Metrics.groupedRowVertical)
                    .background(Palette.paper)
                    // A new payment rises into place inside the save's animation.
                    .transition(reduceMotion ? .opacity : .appRise)
                }
            } empty: {
                VStack(spacing: Metrics.rowTextSpacing) {
                    Image.app("sparkles")
                        .font(.sectionTitle)
                        .foregroundStyle(Palette.iron)
                        .accessibilityHidden(true)
                    Text("No payments yet")
                        .font(.rowTitle)
                        .foregroundStyle(Palette.ink)
                    Text("Tap + to add your first one.")
                        .font(.rowDetail)
                        .foregroundStyle(Palette.iron)
                        .multilineTextAlignment(.center)
                }
                .frame(maxWidth: .infinity)
                .padding(.horizontal, Metrics.groupedHorizontal)
                .padding(.vertical, Metrics.sectionSpacing)
            }
        }
        .haptic(.impact(weight: .medium), trigger: deletedCount)
    }

    private func delete(_ payment: Payment) {
        guard store.canDeletePayment(payment) else { return }
        withAnimation(reduceMotion ? .appSnappy : .appSmooth) {
            store.delete(payment)
        }
        deletedCount += 1
    }
}
