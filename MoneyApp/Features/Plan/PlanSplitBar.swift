import SwiftUI

/// Plan's split: the period's money as one block, Bills | Put aside | Free to spend.
/// Drag the handle right to put money aside before payday; every day's number
/// drops to match. VoiceOver swipes up and down to change it a step at a time,
/// and `PlanSetAsideStepper` below the bar does the same for everyone.
///
/// The Put aside slot is always there, dashed and empty at £0, so nothing pops in
/// or out as the handle crosses zero. The drag follows the finger from wherever
/// it grabbed the handle, and the value lives here (`live`) while dragging, so the
/// store saves once, on release.
struct PlanSplitBar: View {
    /// The period's plan, bills and what's already put aside, in plan-currency minor units.
    let limit: Int
    let bills: Int
    let setAside: Int
    let maxSetAside: Int
    let currencyCode: String
    /// How many bills make up `bills`, shown as "3 bills" under the amount.
    var billCount: Int = 0
    /// The value under your finger while dragging; nil otherwise. The hero number reads it.
    @Binding var live: Int?
    let onCommit: @MainActor (Int) -> Void

    @Environment(\.locale) private var locale
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// What was put aside when the current drag began; nil when not dragging.
    @State private var dragStart: Int?
    /// Counts meaningful drag milestones, with a monotonic feedback cooldown.
    @State private var selectionTicks = 0
    @State private var lastTickAt: ContinuousClock.Instant?
    @State private var cancellationTask: Task<Void, Never>?
    @State private var dragGeneration = 0
    /// True only while the finger is down. Resets by itself when the system cancels the
    /// drag (a call, Control Center, a scroll taking over), when `onEnded` never runs.
    @GestureState private var isDragging = false

    private let height: CGFloat = 200
    private let gap: CGFloat = 3
    /// The empty slot's width at £0: room for the handle and "£0".
    @ScaledMetric(relativeTo: .title3) private var minSlot: CGFloat = 44

    var body: some View {
        let saved = live ?? setAside
        let free = max(0, limit.subtractingClamped(bills).subtractingClamped(saved))

        // GeometryReader takes the full width it's offered, so the three blocks
        // always fill the bar and the handle sits exactly on their seam.
        GeometryReader { proxy in
            let geometry = PlanSplit.Geometry(width: proxy.size.width, gap: gap, minSlot: min(minSlot, max(0, proxy.size.width - gap * 2)), limit: limit, bills: bills)
            let slotWidth = geometry.slotWidth(saved: saved)

            ZStack(alignment: .leading) {
                HStack(spacing: gap) {
                    block(title: "Bills", amount: bills, detail: billsDetail, fill: Palette.care.opacity(0.18), text: Palette.ink)
                        .frame(width: geometry.billsWidth)
                        .clipShape(.rect(topLeadingRadius: Metrics.cardRadius, bottomLeadingRadius: Metrics.cardRadius, bottomTrailingRadius: Metrics.chipRadius, topTrailingRadius: Metrics.chipRadius))
                    slot(saved: saved)
                        .frame(width: slotWidth)
                    block(title: "Free to spend", amount: free, detail: nil, fill: Palette.violetText, text: Palette.inkInverse)
                        .frame(maxWidth: .infinity)
                        .clipShape(.rect(topLeadingRadius: Metrics.chipRadius, bottomLeadingRadius: Metrics.chipRadius, bottomTrailingRadius: Metrics.cardRadius, topTrailingRadius: Metrics.cardRadius))
                }

                // Only the handle takes the drag, so the page still scrolls from the bar.
                handle
                    .scaleEffect(dragStart != nil && !reduceMotion ? 1.1 : 1)
                    .gesture(drag(geometry: geometry))
                    .position(x: geometry.billsWidth + gap + slotWidth + gap / 2, y: height / 2)
            }
            // Glide on a tap of the stepper or a commit; follow the finger exactly while dragging.
            .animation(dragStart == nil && !reduceMotion ? .appSnappy : nil, value: saved)
        }
        .frame(height: height)
        // A cancelled drag: put the handle back where the store has it, save nothing.
        .onChange(of: isDragging) { _, dragging in
            if !dragging, dragStart != nil {
                // GestureState may reset just before onEnded. Give release the current
                // actor turn to commit before treating the reset as cancellation.
                let generation = dragGeneration
                cancellationTask?.cancel()
                cancellationTask = Task { @MainActor in
                    await Task.yield()
                    guard !Task.isCancelled, !isDragging, generation == dragGeneration, dragStart != nil else { return }
                    endDrag()
                }
            }
        }
        .onDisappear(perform: endDrag)
        // At most one selection tick per meaningful milestone crossing.
        .haptic(.selection, trigger: selectionTicks)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text("Put aside before payday"))
        .accessibilityValue(Text("\(money(bills)) bills, \(money(saved)) put aside, \(money(free)) free to spend"))
        .accessibilityAdjustableAction { direction in
            switch direction {
            case .increment: onCommit(min(maxSetAside, saved.addingClamped(step)))
            case .decrement: onCommit(max(0, saved.subtractingClamped(step)))
            @unknown default: break
            }
        }
    }

    // MARK: Drag

    private func drag(geometry: PlanSplit.Geometry) -> some Gesture {
        DragGesture(minimumDistance: 2)
            .updating($isDragging) { _, state, _ in state = true }
            .onChanged { value in
                let start = dragStart ?? setAside
                if dragStart == nil {
                    cancellationTask?.cancel()
                    dragGeneration &+= 1
                    var transaction = Transaction(animation: nil)
                    transaction.disablesAnimations = true
                    withTransaction(transaction) { dragStart = start }
                }
                let next = PlanSplit.setAside(
                    from: start,
                    dragged: value.translation.width,
                    track: geometry.track,
                    room: max(0, limit.subtractingClamped(bills)),
                    max: maxSetAside,
                    step: step
                )
                tickMilestone(from: live ?? setAside, to: next)
                var transaction = Transaction(animation: nil)
                transaction.disablesAnimations = true
                withTransaction(transaction) { live = next }
            }
            // Commit before clearing the preview, so the saved number replaces it without a snap.
            .onEnded { value in
                let final = PlanSplit.setAside(
                    from: dragStart ?? setAside,
                    dragged: value.translation.width,
                    track: geometry.track,
                    room: max(0, limit.subtractingClamped(bills)),
                    max: maxSetAside,
                    step: step
                )
                cancellationTask?.cancel()
                guard dragStart != nil else { return }
                var transaction = Transaction(animation: nil)
                transaction.disablesAnimations = true
                withTransaction(transaction) {
                    onCommit(final)
                    endDrag()
                }
            }
    }

    private func endDrag() {
        cancellationTask?.cancel()
        cancellationTask = nil
        live = nil
        dragStart = nil
        lastTickAt = nil
    }

    private func tickMilestone(from previous: Int, to next: Int) {
        guard maxSetAside > 0, previous != next else { return }
        // Use Decimal to avoid overflowing Int when computing percentage buckets.
        func bucket(_ value: Int) -> Int {
            NSDecimalNumber(decimal: Decimal(value) * 10 / Decimal(maxSetAside)).intValue
        }
        guard next == 0 || next == maxSetAside || bucket(previous) != bucket(next) else { return }
        let now = ContinuousClock.now
        if let lastTickAt, lastTickAt.duration(to: now) < .milliseconds(120) { return }
        lastTickAt = now
        selectionTicks &+= 1
    }

    // MARK: Pieces

    /// One coloured block, words at the bottom. When the block is too thin for its
    /// title, show the full or compact amount, then an unlabelled segment.
    private func block(title: LocalizedStringResource, amount: Int, detail: Text?, fill: Color, text: Color, horizontalPadding: CGFloat = 12) -> some View {
        fill
            .overlay(alignment: .bottomLeading) {
                ViewThatFits(in: .horizontal) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(title)
                            .font(.medeo(15, weight: .semibold, relativeTo: .subheadline))
                        amountText(amount)
                        if let detail {
                            detail
                                .font(.caption)
                                .opacity(0.85)
                        }
                    }
                    amountText(amount)
                    amountText(amount, compact: true)
                    Color.clear
                }
                .lineLimit(1)
                .foregroundStyle(text)
                .padding(.horizontal, horizontalPadding)
                .padding(.vertical, 12)
            }
            .clipped()
    }

    /// Put aside: a filled block once there's money in it, an empty dashed slot at £0.
    private func slot(saved: Int) -> some View {
        let shape = RoundedRectangle(cornerRadius: Metrics.chipRadius)
        return block(title: "Put aside", amount: saved, detail: nil, fill: saved > 0 ? Palette.ok.opacity(0.22) : .clear, text: Palette.ink, horizontalPadding: 4)
            .clipShape(shape)
            .overlay {
                shape
                    .strokeBorder(Palette.ok.opacity(saved > 0 ? 0 : 0.55), style: StrokeStyle(lineWidth: 1.5, dash: [4, 3]))
            }
    }

    /// The same typography for full and localized compact amounts.
    private func amountText(_ amount: Int, compact: Bool = false) -> some View {
        Text(compact ? Money(minorUnits: amount, currencyCode: currencyCode).compactFormatted(locale: locale) : money(amount))
            .font(.sectionTitle)
            .monospacedDigit()
            // The bar's own animation moves the blocks; the digits roll with it.
            .rollingNumber(amount, animated: false)
    }

    private var billsDetail: Text? {
        billCount > 0 ? Text("^[\(billCount) bill](inflect: true)") : nil
    }

    /// 44 pt wide, so it's easy to catch; the visible grip is narrower.
    private var handle: some View {
        RoundedRectangle(cornerRadius: Metrics.chipRadius)
            .fill(Palette.paper)
            .frame(width: 28, height: 44)
            .overlay {
                HStack(spacing: 3) {
                    Capsule().fill(Palette.ash).frame(width: 2, height: 16)
                    Capsule().fill(Palette.ash).frame(width: 2, height: 16)
                }
            }
            .shadow(color: Palette.obsidian.opacity(0.25), radius: 4, y: 2)
            .frame(width: Metrics.minTapTarget, height: 88)
            .contentShape(.rect)
    }

    /// One drag step: about 1% of the plan, rounded to 1, 2 or 5 of a power of ten.
    private var step: Int {
        PlanSplit.step(limit: limit, currencyCode: currencyCode)
    }

    private func money(_ minorUnits: Int) -> String {
        Money(minorUnits: minorUnits, currencyCode: currencyCode).formatted(locale: locale, showsFraction: false)
    }
}
