import SwiftUI

/// Pure transient presentation state for Today's "Due before payday" section.
/// Keeps brief paid-acknowledgement tiles in their original slots while the
/// authoritative financial mutation has already committed to `MoneyStore`, then
/// releases them cleanly once the completion beat finishes.
struct BillsDuePresentationState: Equatable {
    /// Bills currently showing their brief green "Paid ✓" confirmation before dismissal.
    private(set) var completingIDs: Set<Bill.ID> = []
    /// Slot order captured when a bill enters completion so remaining tiles don't jump
    /// under the user's finger during the brief acknowledgement beat.
    private(set) var slotOrder: [Bill.ID] = []

    func isCompleting(_ id: Bill.ID) -> Bool {
        completingIDs.contains(id)
    }

    /// Returns `true` if `id` transitioned into the transient completing state; `false`
    /// if it was already completing (guards against duplicate taps / duplicate scheduling).
    @discardableResult
    mutating func beginCompletion(_ id: Bill.ID, visibleOrder: [Bill.ID]) -> Bool {
        guard !completingIDs.contains(id) else { return false }
        if slotOrder.isEmpty {
            slotOrder = visibleOrder
        } else {
            for visibleID in visibleOrder where !slotOrder.contains(visibleID) {
                slotOrder.append(visibleID)
            }
        }
        completingIDs.insert(id)
        return true
    }

    mutating func finishCompletion(_ id: Bill.ID) {
        completingIDs.remove(id)
        slotOrder.removeAll { $0 == id }
        if completingIDs.isEmpty {
            slotOrder.removeAll()
        }
    }

    /// Reconciles against the latest unpaid due bills (e.g., if a payment is deleted/undone
    /// and a bill becomes unpaid again, drop any stale completion state for it).
    mutating func reconcile(unpaidDueIDs: Set<Bill.ID>) {
        let restored = completingIDs.intersection(unpaidDueIDs)
        guard !restored.isEmpty else { return }
        completingIDs.subtract(restored)
        if completingIDs.isEmpty {
            slotOrder.removeAll()
        }
    }

    mutating func reset() {
        completingIDs.removeAll()
        slotOrder.removeAll()
    }

    /// Resolves the tiles to display: currently unpaid due bills plus any transiently
    /// completing paid bills (still inside `planEnd`), keeping slot stability while
    /// completing and returning to due-date order once all completions settle.
    func displayed(due: [Bill], all: [Bill], planEnd: Date = .distantFuture) -> [Bill] {
        guard !completingIDs.isEmpty else { return due }
        let dueByID = Dictionary(uniqueKeysWithValues: due.map { ($0.id, $0) })
        let completingBills: [Bill.ID: Bill] = Dictionary(
            uniqueKeysWithValues: all.compactMap { bill in
                guard completingIDs.contains(bill.id), bill.isPaid, bill.dueDate < planEnd else { return nil }
                return (bill.id, bill)
            }
        )
        var result: [Bill] = []
        var seen: Set<Bill.ID> = []
        for id in slotOrder {
            if let bill = completingBills[id] ?? dueByID[id], seen.insert(id).inserted {
                result.append(bill)
            }
        }
        for bill in due where seen.insert(bill.id).inserted {
            result.append(bill)
        }
        return result
    }
}

/// Today's "Due before payday": the next unpaid bills in this cycle as tiles, two
/// to a row. One column at accessibility text sizes, so nothing is squeezed.
///
/// Marking a bill paid commits the payment immediately, briefly shows the green
/// "Paid ✓" confirmation in place so remaining buttons don't jump under the finger,
/// and then smoothly dismisses the tile (collapsing the whole section when the final
/// bill is paid).
struct BillsDueSection: View {
    var isMasked = false
    var onEdit: ((Bill) -> Void)? = nil
    @Environment(MoneyStore.self) private var store
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var presentation = BillsDuePresentationState()
    @State private var dismissalTasks: [Bill.ID: Task<Void, Never>] = [:]
    @State private var paidTrigger = 0

    /// Brief acknowledgement beat before the `.appSmooth` (300 ms) dismissal begins:
    /// 180 ms + 300 ms = 480 ms total (~370 ms opacity-only under Reduce Motion).
    private var acknowledgementDuration: Duration {
        reduceMotion ? .milliseconds(150) : .milliseconds(180)
    }

    private var bills: [Bill] {
        presentation.displayed(due: store.billsDueBeforePayday, all: store.bills, planEnd: store.plan.end)
    }

    /// Legacy helper preserved for cycle-boundary and slot-order unit tests.
    static func shown(pinned: [Bill.ID], due: [Bill], all: [Bill], planEnd: Date = .distantFuture) -> [Bill] {
        let kept = pinned.compactMap { id in all.first { $0.id == id && $0.dueDate < planEnd } }
        return kept + due.filter { !pinned.contains($0.id) }
    }

    var body: some View {
        Group {
            if !bills.isEmpty {
                VStack(alignment: .leading, spacing: Metrics.rowSpacing) {
                    SectionHeader(title: "Due before payday")

                    LazyVGrid(columns: columns, alignment: .leading, spacing: Metrics.rowSpacing) {
                        let isSingleCompact = bills.count == 1 && !dynamicTypeSize.isAccessibilitySize
                        ForEach(bills) { bill in
                            BillTile(
                                bill: bill,
                                isMasked: isMasked,
                                isCompleting: presentation.isCompleting(bill.id),
                                isFullWidth: isSingleCompact,
                                onEdit: onEdit,
                                onMarkPaid: { handleMarkPaid(bill) }
                            )
                            .transition(reduceMotion ? .opacity : tileRemovalTransition)
                        }
                    }
                }
                .transition(reduceMotion ? .opacity : sectionRemovalTransition)
            }
        }
        .haptic(.success, trigger: paidTrigger)
        .onChange(of: store.billsDueBeforePayday.map(\.id)) { _, newIDs in
            let unpaidSet = Set(newIDs)
            for id in unpaidSet {
                dismissalTasks.removeValue(forKey: id)?.cancel()
            }
            withAnimation(reduceMotion ? .appSnappy : .appSmooth) {
                presentation.reconcile(unpaidDueIDs: unpaidSet)
            }
        }
        .onChange(of: store.plan.end) { _, _ in
            cancelAllDismissals()
        }
        .onChange(of: store.startOfToday) { _, _ in
            cancelAllDismissals()
        }
        .onDisappear {
            cancelAllDismissals()
        }
    }

    private var tileRemovalTransition: AnyTransition {
        .asymmetric(
            insertion: .appRise,
            removal: .opacity.combined(with: .scale(scale: 0.94))
        )
    }

    private var sectionRemovalTransition: AnyTransition {
        .asymmetric(
            insertion: .appRise,
            removal: .opacity.combined(with: .scale(scale: 0.98, anchor: .top))
        )
    }

    private func handleMarkPaid(_ bill: Bill) {
        guard !presentation.isCompleting(bill.id), store.canMarkPaid(bill) else { return }
        let currentOrder = bills.map(\.id)
        let paid = withAnimation(reduceMotion ? .appSnappy : .appSmooth) {
            store.markPaid(bill)
        }
        guard paid else { return }

        paidTrigger += 1
        withAnimation(.appSnappy) {
            _ = presentation.beginCompletion(bill.id, visibleOrder: currentOrder)
        }

        dismissalTasks[bill.id]?.cancel()
        let billID = bill.id
        let dwell = acknowledgementDuration
        dismissalTasks[billID] = Task { @MainActor in
            do {
                try await Task.sleep(for: dwell)
            } catch {
                return
            }
            guard !Task.isCancelled else { return }
            dismissalTasks.removeValue(forKey: billID)
            withAnimation(reduceMotion ? .appSnappy : .appSmooth) {
                presentation.finishCompletion(billID)
            }
        }
    }

    private func cancelAllDismissals() {
        for task in dismissalTasks.values { task.cancel() }
        dismissalTasks.removeAll()
        presentation.reset()
    }

    private var columns: [GridItem] {
        let column = GridItem(.flexible(), spacing: Metrics.rowSpacing, alignment: .top)
        return (dynamicTypeSize.isAccessibilitySize || bills.count == 1) ? [column] : [column, column]
    }
}

/// One bill: its badge and when it's due, then name and amount, then Paid.
/// Tap the tile to edit the bill; Paid records the payment and marks it paid.
struct BillTile: View {
    let bill: Bill
    var isMasked = false
    var isCompleting = false
    var isFullWidth = false
    var onEdit: ((Bill) -> Void)? = nil
    var onMarkPaid: (() -> Void)? = nil
    @Environment(MoneyStore.self) private var store
    @Environment(\.locale) private var locale
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ScaledMetric(relativeTo: .body) private var badgeSize: CGFloat = 32
    @State private var fallbackPaidTrigger = 0

    private var showsPaidConfirmation: Bool {
        bill.isPaid || isCompleting
    }

    var body: some View {
        Group {
            if isFullWidth {
                fullWidthContent
            } else {
                gridContent
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(Palette.paper, in: .rect(cornerRadius: Metrics.cardRadius))
        .contextMenu {
            if !showsPaidConfirmation, store.canMarkPaid(bill) {
                Button("Mark paid", systemImage: "checkmark.circle", action: markPaid)
            }
            if !showsPaidConfirmation, bill.seriesClosed != true {
                Button("Edit bill", systemImage: "pencil") { onEdit?(bill) }
            }
        }
        .haptic(.success, trigger: fallbackPaidTrigger)
    }

    private var fullWidthContent: some View {
        HStack(alignment: .center, spacing: Metrics.rowSpacing) {
            Button { onEdit?(bill) } label: {
                HStack(alignment: .center, spacing: Metrics.rowSpacing) {
                    badge
                    VStack(alignment: .leading, spacing: Metrics.rowTextSpacing) {
                        Text(bill.name)
                            .font(.rowTitle)
                            .foregroundStyle(Palette.ink)
                            .lineLimit(1)
                        Text(bill.dueDate, format: .relative(presentation: .named))
                            .font(.rowDetail)
                            .foregroundStyle(Palette.iron)
                            .lineLimit(1)
                    }
                    Spacer(minLength: 4)
                    Text(isMasked ? "••••••" : bill.amount.formatted(locale: locale))
                        .font(.sectionTitle)
                        .foregroundStyle(Palette.ink)
                        .monospacedDigit()
                        .lineLimit(1)
                        .minimumScaleFactor(0.75)
                        .layoutPriority(1)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .disabled(bill.seriesClosed == true || showsPaidConfirmation)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Text(spokenSummary))
            .accessibilityHint(showsPaidConfirmation ? Text("") : Text("Edit bill"))

            if showsPaidConfirmation {
                paidStateCompact
            } else if store.canMarkPaid(bill) {
                paidButtonCompact
            }
        }
    }

    private var gridContent: some View {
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
                            .monospacedDigit()
                            .lineLimit(1)
                            .minimumScaleFactor(0.7)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .disabled(bill.seriesClosed == true || showsPaidConfirmation)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Text(spokenSummary))
            .accessibilityHint(showsPaidConfirmation ? Text("") : Text("Edit bill"))

            Spacer(minLength: 0)

            if showsPaidConfirmation {
                paidState
            } else if store.canMarkPaid(bill) {
                paidButton
            }
        }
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

    private var paidButtonCompact: some View {
        Button(action: markPaid) {
            Text("Paid")
                .font(.medeo(15, weight: .semibold, relativeTo: .subheadline))
                .foregroundStyle(Palette.violetText)
                .lineLimit(1)
                .padding(.horizontal, 16)
                .frame(minHeight: Metrics.minTapTarget)
                .background(Palette.lavender, in: .capsule)
                .contentShape(.capsule)
        }
        .buttonStyle(PressableButtonStyle(emitsHaptic: false))
        .accessibilityLabel(Text("Mark \(bill.name) paid"))
    }

    private var paidStateCompact: some View {
        Label {
            Text("Paid")
        } icon: {
            Image.app("checkmark")
                .scaleEffect(showsPaidConfirmation ? 1 : (reduceMotion ? 1 : 0.72))
        }
        .font(.medeo(15, weight: .semibold, relativeTo: .subheadline))
        .foregroundStyle(Palette.ok)
        .lineLimit(1)
        .padding(.horizontal, 14)
        .frame(minHeight: Metrics.minTapTarget)
        .background(Palette.ok.opacity(0.12), in: .capsule)
        .transition(reduceMotion ? .opacity : .opacity.combined(with: .scale(scale: 0.96)))
        .accessibilityLabel(Text(verbatim: "\(bill.name), \(AppLanguage.localized("Paid", locale: locale))"))
    }

    /// Where the button was: the same size, so nothing moves, and it says it worked.
    private var paidState: some View {
        Label {
            Text("Paid")
        } icon: {
            Image.app("checkmark")
                .scaleEffect(showsPaidConfirmation ? 1 : (reduceMotion ? 1 : 0.72))
        }
        .font(.medeo(15, weight: .semibold, relativeTo: .subheadline))
        .foregroundStyle(Palette.ok)
        .lineLimit(1)
        .minimumScaleFactor(0.85)
        .frame(maxWidth: .infinity, minHeight: Metrics.minTapTarget)
        .background(Palette.ok.opacity(0.12), in: .capsule)
        .transition(reduceMotion ? .opacity : .opacity.combined(with: .scale(scale: 0.96)))
        .accessibilityLabel(Text(verbatim: "\(bill.name), \(AppLanguage.localized("Paid", locale: locale))"))
    }

    private var spokenSummary: String {
        let due = bill.dueDate.formatted(.relative(presentation: .named).locale(locale))
        let amount = isMasked ? AppLanguage.localized("Hidden", locale: locale) : bill.amount.formatted(locale: locale)
        if showsPaidConfirmation { return "\(bill.name), \(amount), " + AppLanguage.localized("Paid", locale: locale) }
        return "\(bill.name), \(amount), \(due)"
    }

    private func markPaid() {
        if let onMarkPaid {
            onMarkPaid()
        } else if withAnimation(reduceMotion ? nil : .appSmooth, { store.markPaid(bill) }) {
            fallbackPaidTrigger += 1
        }
    }
}
