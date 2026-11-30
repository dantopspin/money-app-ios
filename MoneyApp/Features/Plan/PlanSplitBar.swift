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

    private let height: CGFloat = 200
    private let gap: CGFloat = 3

    var body: some View {
        let saved = live ?? setAside
        let free = max(0, limit - bills - saved)

        HStack(spacing: gap) {
            segment(title: "Bills", amount: bills, fill: Palette.care.opacity(0.25), text: Palette.careText, share: bills)
            segment(title: "Put aside", amount: saved, fill: Palette.ok.opacity(0.2), text: Palette.ok, share: saved)
            segment(title: "Free to spend", amount: free, fill: Palette.violet, text: Palette.ink, share: nil)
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
        .haptic(.selection, trigger: saved)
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

    /// One drag step: 10 in the currency's main unit (£10, ¥10).
    private var step: Int {
        PlanSplit.step(currencyCode: currencyCode)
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
    /// 10 in the currency's main unit.
    static func step(currencyCode: String) -> Int {
        var step = 10
        for _ in 0..<CurrencyInfo.fractionDigits(for: currencyCode) { step *= 10 }
        return step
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
