import SwiftUI

/// Today's "Due before payday": the next unpaid bills in this cycle as tiles, two
/// to a row. One column at accessibility text sizes, so nothing is squeezed.
///
/// A bill marked paid stays where it is, as "Paid ✓", until Today next appears.
/// Removing it at once slid the next bill's Paid button under the finger, so a
/// quick second tap paid the wrong bill.
struct BillsDueSection: View {
    var isMasked = false
    var onEdit: ((Bill) -> Void)? = nil
    @Environment(MoneyStore.self) private var store
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    /// The bills shown when Today appeared, in their places.
    @State private var pinned: [Bill.ID] = []

    private var bills: [Bill] {
        BillsDueSection.shown(pinned: pinned, due: store.billsDueBeforePayday, all: store.bills, planEnd: store.plan.end)
    }

    /// The pinned bills as they are now (paid or not, while they still exist in this cycle),
    /// then any newly due ones after them.
    static func shown(pinned: [Bill.ID], due: [Bill], all: [Bill], planEnd: Date = .distantFuture) -> [Bill] {
        let kept = pinned.compactMap { id in all.first { $0.id == id && $0.dueDate < planEnd } }
        return kept + due.filter { !pinned.contains($0.id) }
    }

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
                        BillTile(bill: bill, isMasked: isMasked, onEdit: onEdit)
                    }
                }
            }
        }
        .onAppear { pinned = store.billsDueBeforePayday.map(\.id) }
        .onChange(of: store.plan.end) { _, _ in
            pinned = store.billsDueBeforePayday.map(\.id)
        }
        .onChange(of: store.startOfToday) { _, _ in
            pinned = store.billsDueBeforePayday.map(\.id)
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
    var onEdit: ((Bill) -> Void)? = nil
    @Environment(MoneyStore.self) private var store
    @Environment(\.locale) private var locale
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ScaledMetric(relativeTo: .body) private var badgeSize: CGFloat = 32
    @State private var paidTrigger = 0

    var body: some View {
        VStack(alignment: .leading, spacing: Metrics.rowSpacing) {
            Button { onEdit?(bill) } label: {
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

            if bill.isPaid {
                paidState
            } else if store.canMarkPaid(bill) {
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
                Button("Edit bill", systemImage: "pencil") { onEdit?(bill) }
            }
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

    /// Where the button was: the same size, so nothing moves, and it says it worked.
    private var paidState: some View {
        Label { Text("Paid") } icon: { Image.app("checkmark") }
            .font(.medeo(15, weight: .semibold, relativeTo: .subheadline))
            .foregroundStyle(Palette.ok)
            .lineLimit(1)
            .minimumScaleFactor(0.85)
            .frame(maxWidth: .infinity, minHeight: Metrics.minTapTarget)
            .background(Palette.ok.opacity(0.12), in: .capsule)
            .transition(.opacity)
    }

    private var spokenSummary: String {
        let due = bill.dueDate.formatted(.relative(presentation: .named).locale(locale))
        let amount = isMasked ? AppLanguage.localized("Hidden", locale: locale) : bill.amount.formatted(locale: locale)
        if bill.isPaid { return "\(bill.name), \(amount), " + AppLanguage.localized("Paid", locale: locale) }
        return "\(bill.name), \(amount), \(due)"
    }

    private func markPaid() {
        if withAnimation(reduceMotion ? nil : .appSmooth, { store.markPaid(bill) }) { paidTrigger += 1 }
    }
}
