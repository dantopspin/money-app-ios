import SwiftUI

/// Onboarding is one object becoming clearer, not eight screens: your card is
/// picked up on Welcome, filled in, carried through payday, carved by bills, divided
/// into days, and one day becomes Today's bar. These are the ids that fly between
/// steps (`Hero`, `matchedGeometryEffect`) and the views at each end.
///
///     Welcome promise card → Card form → Payday mini card → Bills money card
///     → Reveal money card ─(a day's slice)→ Today figure → First payment figure → Today
enum OnboardingHero {
    /// Your money as one object: the card, then the allocation it becomes.
    static let money = "onboarding.money"
    /// One day's slice of money; flies into Today's bar fill.
    static let day = "onboarding.day"
    /// Today's number and bar, from the reveal into First payment.
    static let figure = "onboarding.figure"
}

extension Namespace.ID {
    func hero(_ id: String) -> Hero { Hero(id: id, namespace: self) }
}

/// Your card, small, at the top of Payday: it stays in view while you answer.
struct OnboardingMiniCard: View {
    let name: String
    let balance: String
    let tint: Card.Tint
    var hero: Hero?

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(name)
                .font(.rowTitle)
                .lineLimit(1)
            Spacer(minLength: 8)
            Text(balance)
                .font(.rowValue)
                .monospacedDigit()
                .lineLimit(1)
        }
        .foregroundStyle(tint.foreground)
        .padding(.horizontal, 18)
        .frame(maxWidth: .infinity, minHeight: 56)
        .background(tint.background, in: .rect(cornerRadius: Metrics.tileRadius))
        .overlay {
            RoundedRectangle(cornerRadius: Metrics.tileRadius)
                .strokeBorder(tint.border, lineWidth: 1)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        }
        .hero(hero)
        .accessibilityElement(children: .combine)
    }
}

/// Your money with the bills taken out of it, as one bar: a red segment per bill,
/// the violet rest is what's free. Bills adds segments as you add bills; the reveal
/// takes the bills out, divides the rest into days, and lifts the first day away.
struct MoneyAllocationCard: View {
    enum Stage: Int, Comparable {
        /// Bills on the bar (the Bills step, and the reveal's first beat).
        case allocated
        /// Bills gone: only what's free is left, full width.
        case billsOut
        /// What's free, split into one slice per day until payday.
        case divided
        /// The first slice has left for Today's bar.
        case todayLifted

        static func < (lhs: Stage, rhs: Stage) -> Bool { lhs.rawValue < rhs.rawValue }
    }

    let caption: String
    let balance: Int
    let bills: [BillDraft]
    let days: Int
    let format: (Int) -> String
    var stage: Stage = .allocated
    var hero: Hero?
    /// The first day's slice; only set while it can fly (before `todayLifted`).
    var dayHero: Hero?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var billsTotal: Int { bills.reduce(0) { $0.addingClamped($1.amount) } }
    private var free: Int { max(0, balance - billsTotal) }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(caption)
                        .font(.caption)
                        .foregroundStyle(Palette.iron)
                        .lineLimit(2)
                    Text(format(balance - billsTotal))
                        .font(.tileValue)
                        .foregroundStyle(balance - billsTotal < 0 ? Palette.over : Palette.ink)
                        .lineLimit(1)
                        .minimumScaleFactor(0.6)
                        .contentTransition(reduceMotion ? .opacity : .numericText(value: Double(balance - billsTotal)))
                }
                Spacer(minLength: 8)
                if billsTotal > 0 {
                    Text("−\(format(billsTotal))")
                        .font(.rowValue)
                        .foregroundStyle(Palette.careText)
                        .contentTransition(reduceMotion ? .opacity : .numericText(value: Double(billsTotal)))
                }
            }
            bar
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Palette.paper, in: .rect(cornerRadius: Metrics.cardRadius))
        .hero(hero)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text("\(caption). \(format(free)) left after bills."))
    }

    // MARK: The bar

    private var bar: some View {
        GeometryReader { proxy in
            let width = proxy.size.width
            // Bills more than the money: the bills fill the bar between them.
            let whole = CGFloat(max(balance, billsTotal, 1))
            let showsBills = stage == .allocated
            HStack(spacing: 0) {
                ForEach(Array(bills.enumerated()), id: \.element.id) { index, bill in
                    // Alternate two strengths of the Plan's bill red, so neighbours read apart.
                    Palette.care.opacity(index.isMultiple(of: 2) ? 0.22 : 0.32)
                        .frame(width: showsBills ? max(4, width * CGFloat(bill.amount) / whole) : 0)
                        .padding(.trailing, showsBills ? 2 : 0)
                        .opacity(showsBills ? 1 : 0)
                        .transition(.opacity)
                }
                daySlices(in: width)
            }
        }
        .frame(height: 56)
        // The track, as under Today's number: an empty bar still reads as a bar.
        .background(Palette.lavender)
        .clipShape(.rect(cornerRadius: Metrics.tileRadius))
        .overlay(alignment: .bottomLeading) {
            if free > 0 {
                Text("\(format(free)) free")
                    .font(.rowValue)
                    .foregroundStyle(Palette.inkInverse)
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                    .padding(12)
                    // Gone as the money divides: the days say it now.
                    .opacity(stage < .divided ? 1 : 0)
                    .frame(maxWidth: .infinity, alignment: .trailing)
            }
        }
    }

    /// What's free, as `slices` blocks with no gaps (it reads as one block) until the
    /// money divides; then the gaps open and each day stands alone. At most 45 slices:
    /// beyond that a day would be thinner than a hairline. The sum says the exact count.
    private func daySlices(in width: CGFloat) -> some View {
        let divided = stage >= .divided
        let slices = max(1, min(days, 45))
        return HStack(spacing: divided ? 3 : 0) {
            ForEach(0..<slices, id: \.self) { index in
                if index == 0 && stage == .todayLifted {
                    // Holds the first day's place while its slice is Today's bar.
                    RoundedRectangle(cornerRadius: Metrics.swatchRadius)
                        .strokeBorder(Palette.violetText.opacity(0.4), style: StrokeStyle(lineWidth: 1, dash: [3, 2]))
                } else {
                    RoundedRectangle(cornerRadius: divided ? Metrics.swatchRadius : 0)
                        .fill(Palette.violetText)
                        .hero(index == 0 ? dayHero : nil)
                }
            }
        }
        .frame(maxWidth: .infinity)
        .opacity(free > 0 ? 1 : 0)
    }
}

/// Today's number as Today draws it ("You can spend today", the amount, the bar),
/// built during onboarding so Today's first look is something already seen.
struct OnboardingFigure: View {
    let title: Text
    let amount: String
    /// What the digits roll with.
    let value: Int
    let progress: Double
    /// False while the reveal is still building it: the track shows, the amount doesn't.
    var showsAmount = true
    var barHero: Hero?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            title
                .font(.rowTitle)
                .foregroundStyle(Palette.ink)
                .opacity(showsAmount ? 1 : 0)
            Text(amount)
                .opacity(showsAmount ? 1 : 0)
                .font(.heroAmount)
                .tracking(-1.0)
                .foregroundStyle(Palette.ink)
                .lineLimit(1)
                .minimumScaleFactor(0.4)
                .contentTransition(reduceMotion ? .opacity : .numericText(value: Double(value)))
            TodayBar(progress: progress, hero: barHero)
                .padding(.top, 6)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
