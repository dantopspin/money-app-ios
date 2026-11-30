import SwiftUI

struct BillRow: View {
    let bill: Bill
    @Environment(MoneyStore.self) private var store
    @Environment(\.locale) private var locale
    @State private var paidTrigger = 0
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    /// Amounts sit in the same trailing column as payment rows, with Mark paid under
    /// the amount. At accessibility sizes everything stacks under the name and nothing truncates.
    var body: some View {
        let isLarge = dynamicTypeSize.isAccessibilitySize

        HStack(alignment: isLarge ? .top : .center, spacing: Metrics.rowSpacing) {
            CategoryIcon(systemImage: bill.systemImage)

            VStack(alignment: .leading, spacing: 2) {
                Text(bill.name)
                    .font(.rowTitle)
                    .lineLimit(isLarge ? 3 : 1)
                Text(bill.dueDate, format: .relative(presentation: .named))
                    .font(.rowDetail)
                    .foregroundStyle(Palette.iron)
                if isLarge {
                    amount
                        .padding(.top, 4)
                    markPaidButton
                }
            }

            if !isLarge {
                Spacer(minLength: 8)

                VStack(alignment: .trailing, spacing: 6) {
                    amount
                    markPaidButton
                }
                .layoutPriority(1)
            }
        }
        .padding(.horizontal)
        .padding(.vertical, 12)
        .frame(minHeight: Metrics.minTapTarget)
        .background(Palette.paper)
        .swipeActions(edge: .leading, allowsFullSwipe: true) {
            Button("Mark paid", systemImage: "checkmark", action: markPaid)
                .tint(Palette.ok)
        }
        .contextMenu {
            Button("Mark paid", systemImage: "checkmark.circle", action: markPaid)
        }
        .haptic(.success, trigger: paidTrigger)
    }

    private var amount: some View {
        Text(bill.amount.formatted(locale: locale))
            .font(.rowValue)
            .lineLimit(1)
    }

    private var markPaidButton: some View {
        Button("Mark paid", action: markPaid)
            .font(.caption)
            .buttonStyle(.bordered)
            .buttonBorderShape(.capsule)
            .controlSize(.small)
    }

    private func markPaid() {
        withAnimation(.appSmooth) {
            store.markPaid(bill)
        }
        paidTrigger += 1
    }
}
