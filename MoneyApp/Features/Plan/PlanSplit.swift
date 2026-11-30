import CoreGraphics

/// The split's arithmetic, kept out of the view so it can be tested.
enum PlanSplit {
    /// Where the bar's blocks sit. Bills take their share of the plan; the rest is
    /// shared by Put aside and Free to spend. Put aside never gets thinner than
    /// `minSlot`, so at £0 it's an empty slot rather than nothing.
    struct Geometry {
        let width: CGFloat
        let gap: CGFloat
        let minSlot: CGFloat
        let limit: Int
        let bills: Int

        private var usable: CGFloat { max(0, width - gap * 2) }

        var billsWidth: CGFloat {
            guard limit > 0 else { return 0 }
            return max(0, min(usable - minSlot, usable * CGFloat(bills) / CGFloat(limit)))
        }

        /// What Put aside and Free to spend share.
        private var rest: CGFloat { max(0, usable - billsWidth) }

        /// How far the handle travels from £0 to everything after bills.
        var track: CGFloat { max(0, rest - minSlot) }

        func slotWidth(saved: Int) -> CGFloat {
            let room = limit - bills
            guard room > 0 else { return minSlot }
            let share = CGFloat(min(max(0, saved), room)) / CGFloat(room)
            return minSlot + track * share
        }
    }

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

    /// The amount put aside after dragging the handle `dragged` points from where it
    /// was grabbed, when the drag began at `start`. Relative to the grab, so the handle
    /// never jumps to the finger. Snapped to `step`, never below 0 or above `max`.
    static func setAside(from start: Int, dragged: CGFloat, track: CGFloat, room: Int, max upper: Int, step: Int) -> Int {
        let ceiling = Swift.max(0, upper)
        guard track > 0, room > 0, step > 0 else { return Swift.min(Swift.max(0, start), ceiling) }
        let raw = Double(start) + Double(dragged / track) * Double(room)
        let snapped = Int((raw / Double(step)).rounded()) * step
        return Swift.min(Swift.max(0, snapped), ceiling)
    }
}
