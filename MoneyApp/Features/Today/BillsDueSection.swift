import SwiftUI

/// Today's "Due before payday": the next unpaid bills in this cycle as tiles, two
/// to a row. One column at accessibility text sizes, so nothing is squeezed.
struct BillsDueSection: View {
    let bills: [Bill]
    var isMasked = false
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        VStack(alignment: .leading, spacing: Metrics.rowSpacing) {
            SectionHeader(title: "Due before payday")

            if bills.isEmpty {
                Text("No bills due before payday.")
                    .font(.rowDetail)
                    .foregroundStyle(Palette.iron)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, Metrics.groupedHorizontal)
                    .padding(.vertical, Metrics.groupedVertical)
                    .background(Palette.paper, in: .rect(cornerRadius: Metrics.cardRadius))
            } else {
                LazyVGrid(columns: columns, alignment: .leading, spacing: Metrics.rowSpacing) {
                    ForEach(bills) { bill in
                        BillTile(bill: bill, isMasked: isMasked)
                    }
                }
            }
        }
    }

    private var columns: [GridItem] {
        let column = GridItem(.flexible(), spacing: Metrics.rowSpacing, alignment: .top)
        return dynamicTypeSize.isAccessibilitySize ? [column] : [column, column]
    }
}

/// One bill: its badge and when it's due, then name and amount, then Paid.
/// Tap the tile to edit the bill; Paid records the payment and marks it paid.
struct BillTile: View {
    let bill: Bill
    var isMasked = false
    @Environment(MoneyStore.self) private var store
    @Environment(\.locale) private var locale
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ScaledMetric(relativeTo: .body) private var badgeSize: CGFloat = 32
    @State private var paidTrigger = 0
    @State private var editing = false

    var body: some View {
        VStack(alignment: .leading, spacing: Metrics.rowSpacing) {
            Button { editing = true } label: {
                VStack(alignment: .leading, spacing: 10) {
                    HStack(alignment: .center, spacing: 8) {
                        badge
                        Spacer(minLength: 4)
                        Text(bill.dueDate, format: .relative(presentation: .named))
                            .font(.caption)
                            .foregroundStyle(Palette.iron)
                            .multilineTextAlignment(.trailing)
                            .lineLimit(2)
                    }
                    VStack(alignment: .leading, spacing: Metrics.rowTextSpacing) {
                        Text(bill.name)
                            .font(.rowDetail)
                            .foregroundStyle(Palette.iron)
                            .lineLimit(2)
                        Text(isMasked ? "••••••" : bill.amount.formatted(locale: locale))
                            .font(.sectionTitle)
                            .foregroundStyle(Palette.ink)
                            .lineLimit(1)
                            .minimumScaleFactor(0.7)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .disabled(bill.seriesClosed == true)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Text(spokenSummary))
            .accessibilityHint(Text("Edit bill"))

            Spacer(minLength: 0)

            if store.canMarkPaid(bill) {
                paidButton
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(Palette.paper, in: .rect(cornerRadius: Metrics.cardRadius))
        .contextMenu {
            if store.canMarkPaid(bill) {
                Button("Mark paid", systemImage: "checkmark.circle", action: markPaid)
            }
            if bill.seriesClosed != true {
                Button("Edit bill", systemImage: "pencil") { editing = true }
            }
        }
        .sheet(isPresented: $editing) {
            AddBillSheet(editing: bill, nextDue: store.nextEditableDue(for: bill))
        }
        .haptic(.success, trigger: paidTrigger)
    }

    private var badge: some View {
        Image.app(bill.systemImage)
            .font(.rowDetail)
            .foregroundStyle(Palette.careText)
            .frame(width: badgeSize, height: badgeSize)
            .background(Palette.care.opacity(0.18), in: .rect(cornerRadius: Metrics.iconTileRadius))
            .accessibilityHidden(true)
    }

    /// "Paid", not "Mark paid": it has to fit half a row in Russian and Kazakh on an
    /// iPhone SE. It shrinks a little before it would ever wrap, and VoiceOver hears
    /// the whole action. The press is scale only; the success tick is the one haptic.
    private var paidButton: some View {
        Button(action: markPaid) {
            Text("Paid")
                .font(.medeo(15, weight: .semibold, relativeTo: .subheadline))
                .foregroundStyle(Palette.violetText)
                .lineLimit(1)
                .minimumScaleFactor(0.85)
                .padding(.horizontal, 10)
                .frame(maxWidth: .infinity, minHeight: Metrics.minTapTarget)
                .background(Palette.lavender, in: .capsule)
                .contentShape(.capsule)
        }
        .buttonStyle(PressableButtonStyle(emitsHaptic: false))
        .accessibilityLabel(Text("Mark \(bill.name) paid"))
    }

    private var spokenSummary: String {
        let due = bill.dueDate.formatted(.relative(presentation: .named))
        let amount = isMasked ? String(localized: "Hidden") : bill.amount.formatted(locale: locale)
        return "\(bill.name), \(amount), \(due)"
    }

    private func markPaid() {
        if withAnimation(reduceMotion ? nil : .appSmooth, { store.markPaid(bill) }) { paidTrigger += 1 }
    }
}
