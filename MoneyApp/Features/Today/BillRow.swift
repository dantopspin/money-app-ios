import SwiftUI

struct BillRow: View {
    let bill: Bill
    var isMasked = false
    @Environment(MoneyStore.self) private var store
    @Environment(\.locale) private var locale
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var paidTrigger = 0
    @State private var editing = false
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    /// Amounts sit in the same trailing column as payment rows, with Mark paid under
    /// the amount. At accessibility sizes everything stacks under the name and nothing truncates.
    var body: some View {
        let isLarge = dynamicTypeSize.isAccessibilitySize

        let layout = isLarge
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: Metrics.rowTextSpacing))
            : AnyLayout(HStackLayout(spacing: Metrics.rowSpacing))
        layout {
            Button { editing = true } label: {
                HStack(spacing: Metrics.rowSpacing) {
                    CategoryIcon(systemImage: bill.systemImage)
                    VStack(alignment: .leading, spacing: Metrics.rowTextSpacing) {
                        Text(bill.name)
                            .font(.rowTitle)
                            .lineLimit(isLarge ? nil : 1)
                        Text(bill.dueDate, format: .relative(presentation: .named))
                            .font(.rowDetail)
                            .foregroundStyle(Palette.iron)
                        if isLarge { amount }
                    }
                    Spacer(minLength: 4)
                    if !isLarge { amount }
                }
                .frame(minHeight: Metrics.minTapTarget)
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .disabled(bill.seriesClosed == true)
            .accessibilityHint(Text("Edit bill"))
            if canMarkPaid { markPaidButton }
        }
        .padding(.horizontal, Metrics.groupedHorizontal)
        .padding(.vertical, Metrics.groupedRowVertical)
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
        if withAnimation(reduceMotion ? nil : .appSmooth, { store.markPaid(bill) }) { paidTrigger += 1 }
    }
}
