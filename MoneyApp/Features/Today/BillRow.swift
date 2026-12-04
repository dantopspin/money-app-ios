import SwiftUI

struct BillRow: View {
    let bill: Bill
    var isMasked = false
    @Environment(MoneyStore.self) private var store
    @Environment(\.locale) private var locale
    @State private var paidTrigger = 0
    @State private var editing = false
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    /// Amounts sit in the same trailing column as payment rows, with Mark paid under
    /// the amount. At accessibility sizes everything stacks under the name and nothing truncates.
    var body: some View {
        let isLarge = dynamicTypeSize.isAccessibilitySize

        HStack(alignment: isLarge ? .top : .center, spacing: Metrics.rowSpacing) {
            Button { editing = true } label: {
                HStack(spacing: Metrics.rowSpacing) {
                    CategoryIcon(systemImage: bill.systemImage)
                    VStack(alignment: .leading, spacing: 2) {
                Text(bill.name)
                    .font(.rowTitle)
                    .lineLimit(isLarge ? 3 : 1)
                Text(bill.dueDate, format: .relative(presentation: .named))
                    .font(.rowDetail)
                    .foregroundStyle(Palette.iron)
                        if isLarge { amount.padding(.top, 4) }
                    }
                    Spacer(minLength: 4)
                    if bill.seriesClosed != true {
                        Image.app("chevron.right")
                            .font(.footnote.weight(.semibold))
                            .foregroundStyle(Palette.ash)
                            .accessibilityHidden(true)
                    }
                }
                .frame(minHeight: Metrics.minTapTarget)
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .disabled(bill.seriesClosed == true)
            if isLarge && canMarkPaid { markPaidButton }

            if !isLarge {
                Spacer(minLength: 8)

                VStack(alignment: .trailing, spacing: 6) {
                    amount
                    if canMarkPaid { markPaidButton }
                }
                .layoutPriority(1)
            }
        }
        .padding(.horizontal)
        .padding(.vertical, 12)
        .frame(minHeight: Metrics.minTapTarget)
        .background(Palette.paper)
        .swipeActions(edge: .leading, allowsFullSwipe: true) {
            if canMarkPaid {
                Button("Mark paid", systemImage: "checkmark", action: markPaid)
                    .tint(Palette.ok)
            }
        }
        .contextMenu {
            if canMarkPaid {
                Button("Mark paid", systemImage: "checkmark.circle", action: markPaid)
            }
        }
        .sheet(isPresented: $editing) {
            AddBillSheet(editing: bill, nextDue: store.nextEditableDue(for: bill))
        }
        .haptic(.success, trigger: paidTrigger)
    }

    private var canMarkPaid: Bool { store.canMarkPaid(bill) }

    private var amount: some View {
        Text(isMasked ? "••••••" : bill.amount.formatted(locale: locale))
            .accessibilityLabel(isMasked ? Text("Hidden") : Text(bill.amount.formatted(locale: locale)))
            .font(.rowValue)
            .lineLimit(1)
    }

    private var markPaidButton: some View {
        Button("Mark paid", action: markPaid)
            .font(.caption)
            .buttonStyle(.bordered)
            .buttonBorderShape(.capsule)
            .controlSize(.small)
            .frame(minHeight: Metrics.minTapTarget)
    }

    private func markPaid() {
        if withAnimation(.appSmooth, { store.markPaid(bill) }) { paidTrigger += 1 }
    }
}
