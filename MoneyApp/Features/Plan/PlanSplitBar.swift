import SwiftUI

/// Plan's split: the period's money as one block, Bills | Put aside | Free to spend.
/// Drag the handle right to put money aside before payday; every day's number
/// drops to match. VoiceOver swipes up and down to change it a step at a time.
///
/// While dragging, the value lives here (`live`), so the store saves once, on release.
struct PlanSplitBar: View {
    /// The period's plan, bills and what's already put aside, in plan-currency minor units.
    let limit: Int
    let bills: Int
    let setAside: Int
    let maxSetAside: Int
    let currencyCode: String
    /// The value under your finger while dragging; nil otherwise. The hero number reads it.
    @Binding var live: Int?
    let onCommit: @MainActor (Int) -> Void

    @Environment(\.locale) private var locale
    @State private var width: CGFloat = 0

    private let height: CGFloat = 240
    private let gap: CGFloat = 3

    var body: some View {
        let saved = live ?? setAside
        let free = max(0, limit - bills - saved)

        HStack(spacing: gap) {
            segment(title: "Bills", amount: bills, fill: Palette.care.opacity(0.18), text: Palette.careText, share: bills)
            segment(title: "Put aside", amount: saved, fill: Palette.ok.opacity(0.2), text: Palette.ok, share: saved)
            segment(title: "Free to spend", amount: free, fill: Palette.violetText, text: Palette.inkInverse, share: nil)
        }
        .frame(height: height)
        .clipShape(.rect(cornerRadius: Metrics.cardRadius))
        .onGeometryChange(for: CGFloat.self) { proxy in
            proxy.size.width
        } action: { newWidth in
            width = newWidth
        }
        .overlay(alignment: .leading) {
            handle
                .offset(x: handleX(saved) - Metrics.minTapTarget / 2)
        }
        .coordinateSpace(.named(SplitSpace.bar))
        // One tick per tenth of the plan, not per step: a fast drag stays smooth.
        .haptic(.selection, trigger: limit > 0 ? saved * 10 / limit : 0)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text("Put aside before payday"))
        .accessibilityValue(Text("\(money(saved)). \(money(free)) free to spend"))
        .accessibilityAdjustableAction { direction in
            switch direction {
            case .increment: onCommit(min(maxSetAside, saved + step))
            case .decrement: onCommit(max(0, saved - step))
            @unknown default: break
            }
        }
    }

    // MARK: Pieces

    /// A block whose width follows its share of the plan. `share` nil takes the rest.
    @ViewBuilder
    private func segment(title: LocalizedStringResource, amount: Int, fill: Color, text: Color, share: Int?) -> some View {
        let block = VStack(alignment: .leading, spacing: 2) {
            Spacer(minLength: 0)
            Text(title)
                .font(.medeo(15, weight: .semibold, relativeTo: .subheadline))
            Text(money(amount))
                .font(.sectionTitle)
                .monospacedDigit()
        }
        .lineLimit(1)
        .minimumScaleFactor(0.6)
        .foregroundStyle(text)
        .padding(12)
        .frame(maxHeight: .infinity, alignment: .leading)
        .background(fill)

        if let share {
            // Too thin to read: keep the colour, drop the words.
            let blockWidth = segmentWidth(share)
            block
                .opacity(blockWidth < 72 ? 0 : 1)
                .frame(width: blockWidth, alignment: .leading)
                .background(fill)
                .clipped()
        } else {
            block
                .frame(maxWidth: .infinity, alignment: .leading)
        }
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
            .shadow(color: Palette.ink.opacity(0.2), radius: 6, y: 2)
            .frame(width: Metrics.minTapTarget, height: height)
            .contentShape(.rect)
            .gesture(drag)
    }

    private var drag: some Gesture {
        DragGesture(minimumDistance: 2, coordinateSpace: .named(SplitSpace.bar))
            .onChanged { value in
                live = PlanSplit.setAside(at: value.location.x, width: width, limit: limit, bills: bills, max: maxSetAside, step: step)
            }
            .onEnded { _ in
                if let live { onCommit(live) }
                live = nil
            }
    }

    // MARK: Geometry

    private func segmentWidth(_ amount: Int) -> CGFloat {
        guard limit > 0, width > 0 else { return 0 }
        return max(0, width * CGFloat(amount) / CGFloat(limit))
    }

    private func handleX(_ saved: Int) -> CGFloat {
        segmentWidth(bills) + gap + segmentWidth(saved) + (saved > 0 ? gap : 0)
    }

    /// One drag step: about 1% of the plan, rounded to 1, 2 or 5 of a power of ten.
    private var step: Int {
        PlanSplit.step(limit: limit, currencyCode: currencyCode)
    }

    private func money(_ minorUnits: Int) -> String {
        Money(minorUnits: minorUnits, currencyCode: currencyCode).formatted(locale: locale, showsFraction: false)
    }
}

private enum SplitSpace {
    static let bar = "planSplitBar"
}

/// The split's arithmetic, kept out of the view so it can be tested.
enum PlanSplit {
    /// About 1% of the plan, rounded to 1, 2 or 5 × a power of ten, and never less
    /// than one main unit: £20 steps on a £2,000 plan, ₸5,000 on ₸660,000. (Fixed:
    /// a flat 10-unit step meant 66,000 steps for tenge, and the drag lagged and stuck.)
    static func step(limit: Int, currencyCode: String) -> Int {
        var unit = 1
        for _ in 0..<CurrencyInfo.fractionDigits(for: currencyCode) { unit *= 10 }
        let target = max(unit, limit / 100)
        var power = 1
        while power * 10 <= target { power *= 10 }
        for multiple in [5, 2, 1] where power * multiple <= target {
            return power * multiple
        }
        return power
    }

    /// The amount put aside when the handle sits at `x` in a bar `width` wide:
    /// snapped to `step`, never below 0 or above `max`.
    static func setAside(at x: CGFloat, width: CGFloat, limit: Int, bills: Int, max upper: Int, step: Int) -> Int {
        guard width > 0, limit > 0, step > 0 else { return 0 }
        let raw = Double(x / width) * Double(limit) - Double(bills)
        let snapped = Int((raw / Double(step)).rounded()) * step
        return Swift.min(Swift.max(0, snapped), Swift.max(0, upper))
    }
}
