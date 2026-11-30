import SwiftUI

struct PlanBillRow: View {
    let bill: Bill
    @Environment(MoneyStore.self) private var store
    @Environment(\.locale) private var locale

    var body: some View {
        HStack(spacing: Metrics.rowSpacing) {
            CategoryIcon(systemImage: bill.systemImage, tint: bill.isPaid ? Palette.ok : Palette.violetText)

            VStack(alignment: .leading, spacing: 2) {
                Text(bill.name)
                    .font(.rowTitle)
                (bill.isPaid ? Text("Paid") : Text(bill.dueDate, format: .dateTime.day().month()))
                    .font(.rowDetail)
                    .foregroundStyle(Palette.iron)
            }

            Spacer()

            Text(bill.amount.formatted(locale: locale))
                .font(.rowValue)
                .strikethrough(bill.isPaid)
                .foregroundStyle(bill.isPaid ? Palette.iron : Palette.ink)
        }
        .swipeActions(edge: .leading) {
            if !bill.isPaid {
                Button("Mark paid", systemImage: "checkmark") {
                    withAnimation(.appSmooth) { store.markPaid(bill) }
                }
                .tint(Palette.ok)
            }
        }
    }
}
