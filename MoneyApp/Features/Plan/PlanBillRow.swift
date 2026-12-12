import SwiftUI

/// One bill before payday: an orange dot, its name, when it's due, the amount.
/// Due tomorrow reads in orange. Swipe right, long-press or VoiceOver's action marks it paid.
struct PlanBillRow: View {
    let bill: Bill
    var onEdit: ((Bill) -> Void)? = nil
    @Environment(MoneyStore.self) private var store
    @Environment(\.locale) private var locale
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var confirmingStop = false
    @State private var paidTrigger = 0

    var body: some View {
        Button { if bill.seriesClosed != true { onEdit?(bill) } } label: {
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
                    Label { Text(store.categoryName(category, locale: locale)) } icon: { Image.app(store.categorySymbol(category)) }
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
                .lineLimit(1)
                .minimumScaleFactor(0.75)
                .layoutPriority(1)
                .strikethrough(bill.isPaid)
                .foregroundStyle(bill.isPaid ? Palette.iron : Palette.ink)
            }
            .frame(minHeight: Metrics.minTapTarget)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .disabled(bill.seriesClosed == true)
        .frame(minHeight: Metrics.minTapTarget)
        .contentShape(.rect)
        // Opaque, so the swipe reveals the action behind the row, not the card.
        .padding(.vertical, Metrics.groupedRowVertical)
        .background(Palette.paper)
        // Swipe right to mark paid, as on Today (PlanView's scroll view is the container).
        .swipeActions(edge: .leading, allowsFullSwipe: true) {
            if store.canMarkPaid(bill) {
                Button(action: markPaid) {
                    Label { Text("Mark paid") } icon: { Image.app("checkmark") }
                }
                .tint(Palette.ok)
            }
        }
        .contextMenu {
            if bill.seriesClosed != true {
                Button("Edit future bills") { onEdit?(bill) }
                Button("Stop recurring bill", role: .destructive) { confirmingStop = true }
            }
            if store.canMarkPaid(bill) {
                Button { markPaid() } label: {
                    Label { Text("Mark paid") } icon: { Image.app("checkmark") }
                }
            }
        }
        .confirmationDialog("Stop future bills?", isPresented: $confirmingStop, titleVisibility: .visible) {
            Button("Stop future bills", role: .destructive) { _ = store.stopBillSeries(bill) }
        } message: {
            Text("Paid and overdue bills will be kept. Future unpaid bills will be removed.")
        }
        .haptic(.success, trigger: paidTrigger)
        .accessibilityElement(children: .combine)
        .accessibilityActions {
            if store.canMarkPaid(bill) {
                Button("Mark paid", action: markPaid)
            }
        }
    }

    private var days: Int {
        store.calendar.dateComponents([.day], from: store.startOfToday, to: store.calendar.startOfDay(for: bill.dueDate)).day ?? 0
    }

    private var isTomorrow: Bool { !bill.isPaid && days == 1 }

    /// "Tomorrow · Tue 1 Dec", "Mon 7 Dec · in 7 days", "Today", or "Paid".
    private var whenText: String {
        if bill.isPaid { return AppLanguage.localized("Paid", locale: locale) }
        let date = bill.dueDate.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated).locale(locale))
        switch days {
        case ..<0: return AppLanguage.localized("Overdue · \(date)", locale: locale)
        case 0: return AppLanguage.localized("Today · \(date)", locale: locale)
        case 1: return AppLanguage.localized("Tomorrow · \(date)", locale: locale)
        default: return inflected("\(date) · in ^[\(days) day](inflect: true)", locale: locale)
        }
    }

    private func markPaid() {
        guard store.canMarkPaid(bill) else { return }
        if withAnimation(reduceMotion ? .appSnappy : .appSmooth, { store.markPaid(bill) }) {
            paidTrigger += 1
        }
    }
}
