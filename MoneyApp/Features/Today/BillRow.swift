import SwiftUI

struct BillRow: View {
    let bill: Bill
    @Environment(MoneyStore.self) private var store
    @Environment(\.locale) private var locale
    @State private var paidTrigger = 0

    var body: some View {
        HStack(spacing: Metrics.rowSpacing) {
            CategoryIcon(systemImage: bill.systemImage)

            VStack(alignment: .leading, spacing: 2) {
                Text(bill.name)
                    .font(.rowTitle)
                    .lineLimit(1)
                Text(bill.dueDate, format: .relative(presentation: .named))
                    .font(.rowDetail)
                    .foregroundStyle(.secondary)
            }

            Spacer(minLength: 8)

            Text(bill.amount.formatted(locale: locale))
                .font(.rowValue)
                .lineLimit(1)

            Button("Mark paid", action: markPaid)
                .font(.caption)
                .buttonStyle(.bordered)
                .buttonBorderShape(.capsule)
                .controlSize(.small)
        }
        .padding(.horizontal)
        .padding(.vertical, 12)
        .frame(minHeight: Metrics.minTapTarget)
        .background(Palette.bone)
        .swipeActions(edge: .leading, allowsFullSwipe: true) {
            Button("Mark paid", systemImage: "checkmark", action: markPaid)
                .tint(Palette.ok)
        }
        .contextMenu {
            Button("Mark paid", systemImage: "checkmark.circle", action: markPaid)
        }
        .haptic(.success, trigger: paidTrigger)
    }

    private func markPaid() {
        withAnimation(.appSmooth) {
            store.markPaid(bill)
        }
        paidTrigger += 1
    }
}
