import SwiftUI

/// One bill before payday: an orange dot, its name, when it's due, the amount.
/// Due tomorrow reads in orange. Swipe right, long-press or VoiceOver's action marks it paid.
struct PlanBillRow: View {
    let bill: Bill
    @Environment(MoneyStore.self) private var store
    @Environment(\.locale) private var locale
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// The edit sheet or the stop question. One value, so only one can be open.
    @State private var presented: Presented?

    private enum Presented: Identifiable {
        case edit, stop
        var id: Self { self }
    }

    var body: some View {
        Button { if bill.seriesClosed != true { presented = .edit } } label: {
            let layout = dynamicTypeSize.isAccessibilitySize
                ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8))
                : AnyLayout(HStackLayout(spacing: Metrics.rowSpacing))
            layout {
            Circle()
                .fill(bill.isPaid ? Palette.ok : Palette.care)
                .frame(width: 8, height: 8)
                .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: Metrics.rowTextSpacing) {
                Text(bill.name)
                    .font(.rowTitle)
                if let category = bill.category, category != .bills {
                    Label { Text(store.categoryName(category)) } icon: { Image.app(store.categorySymbol(category)) }
                        .font(.rowDetail)
                        .foregroundStyle(Palette.iron)
                }
                Text(whenText)
                    .font(.medeo(15, weight: isTomorrow ? .semibold : .regular, relativeTo: .subheadline))
                    .foregroundStyle(isTomorrow ? Palette.careText : Palette.iron)
            }

            if !dynamicTypeSize.isAccessibilitySize { Spacer(minLength: 8) }

            Text(bill.amount.formatted(locale: locale))
                .font(.rowValue)
                .monospacedDigit()
                .strikethrough(bill.isPaid)
                .foregroundStyle(bill.isPaid ? Palette.iron : Palette.ink)
            }
            .frame(minHeight: Metrics.minTapTarget)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .allowsHitTesting(bill.seriesClosed != true)
        .frame(minHeight: Metrics.minTapTarget)
        .contentShape(.rect)
        // Opaque, so the swipe reveals the action behind the row, not the card.
        .padding(.vertical, Metrics.groupedRowVertical)
        .background(Palette.paper)
        // Swipe right to mark paid, as on Today (PlanView's scroll view is the container).
        .swipeActions(edge: .leading, allowsFullSwipe: true) {
            if !bill.isPaid {
                Button(action: markPaid) {
                    Label { Text("Mark paid") } icon: { Image.app("checkmark") }
                }
                .tint(Palette.ok)
            }
        }
        .contextMenu {
            if bill.seriesClosed != true {
                Button("Edit future bills") { presented = .edit }
                Button("Stop recurring bill", role: .destructive) { presented = .stop }
            }
            if !bill.isPaid {
                Button { markPaid() } label: {
                    Label { Text("Mark paid") } icon: { Image.app("checkmark") }
                }
            }
        }
        .sheet(item: Binding { presented == .edit ? presented : nil } set: { presented = $0 }) { _ in
            AddBillSheet(editing: bill, nextDue: store.nextEditableDue(for: bill))
        }
        .confirmationDialog("Stop future bills?", isPresented: Binding { presented == .stop } set: { if !$0 { presented = nil } }, titleVisibility: .visible) {
            Button("Stop future bills", role: .destructive) { _ = store.stopBillSeries(bill) }
        } message: {
            Text("Paid and overdue bills will be kept. Future unpaid bills will be removed.")
        }
        .accessibilityElement(children: .combine)
        .accessibilityAction(named: Text("Mark paid")) { markPaid() }
    }

    private var days: Int {
        store.calendar.dateComponents([.day], from: store.startOfToday, to: store.calendar.startOfDay(for: bill.dueDate)).day ?? 0
    }

    private var isTomorrow: Bool { !bill.isPaid && days == 1 }

    /// "Tomorrow · Tue 1 Dec", "Mon 7 Dec · in 7 days", "Today", or "Paid".
    private var whenText: String {
        if bill.isPaid { return String(localized: "Paid") }
        let date = bill.dueDate.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated))
        switch days {
        case ..<0: return String(localized: "Overdue · \(date)")
        case 0: return String(localized: "Today · \(date)")
        case 1: return String(localized: "Tomorrow · \(date)")
        default: return inflected("\(date) · in ^[\(days) day](inflect: true)")
        }
    }

    private func markPaid() {
        guard !bill.isPaid else { return }
        _ = withAnimation(reduceMotion ? nil : .appSmooth) { store.markPaid(bill) }
    }
}
