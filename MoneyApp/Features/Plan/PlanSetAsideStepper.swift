import SwiftUI

/// Under the split bar: − and + move Put aside one step, for anyone who'd rather
/// not drag, and the amount in the middle reads out what's set.
struct PlanSetAsideStepper: View {
    let setAside: Int
    let maxSetAside: Int
    let step: Int
    let currencyCode: String
    /// Takes the step, + or −, not the new amount: while the button is held, the
    /// repeats come in before `setAside` here catches up, so the owner adds the step
    /// to what it has saved.
    let onStep: @MainActor (Int) -> Void

    @Environment(\.locale) private var locale
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        let layout = dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 12))
            : AnyLayout(HStackLayout(spacing: 8))
        layout {
            VStack(alignment: .leading, spacing: 2) {
                Text("Put aside")
                    .font(.rowTitle)
                    .foregroundStyle(Palette.ink)
                Text("\(money(step)) a step")
                    .font(.rowDetail)
                    .foregroundStyle(Palette.iron)
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            HStack(spacing: 8) {
                roundButton("Put aside less", symbol: "minus", action: less)
                    .disabled(setAside <= 0)
                Text(money(setAside))
                    .font(.sectionTitle)
                    .monospacedDigit()
                    .rollingNumber(setAside)
                    .lineLimit(1)
                    .minimumScaleFactor(0.5)
                    .frame(minWidth: 56)
                    .frame(maxWidth: dynamicTypeSize.isAccessibilitySize ? .infinity : nil)
                    .accessibilityLabel(Text("Put aside \(money(setAside))"))
                roundButton("Put aside more", symbol: "plus", action: more)
                    .disabled(setAside >= maxSetAside)
            }
        }
        .padding(.vertical, 10)
        .padding(.leading, 16)
        .padding(.trailing, 10)
        .background(Palette.paper, in: .rect(cornerRadius: Metrics.cardRadius))
        .haptic(.selection, trigger: setAside)
    }

    private func roundButton(_ title: LocalizedStringResource, symbol: String, action: @escaping @MainActor () -> Void) -> some View {
        Button(action: action) {
            Label { Text(title) } icon: { Image.app(symbol) }
                .labelStyle(.iconOnly)
                .font(.body.weight(.semibold))
                .foregroundStyle(Palette.ink)
                .frame(width: Metrics.minTapTarget, height: Metrics.minTapTarget)
                .background(Palette.bone, in: .circle)
        }
        .buttonStyle(.pressable)
        // Hold to keep stepping, at the system's repeat rate. Each step commits and
        // ticks the selection haptic; the button disables itself at the bound, which
        // ends the repeat there.
        .buttonRepeatBehavior(.enabled)
    }

    private func less() {
        onStep(-step)
    }

    private func more() {
        onStep(step)
    }

    /// One step from `value`, kept within 0...max. Saturating, so a held button on a
    /// huge amount can't overflow on its way to the bound.
    static func stepped(_ value: Int, by delta: Int, max upper: Int) -> Int {
        let ceiling = Swift.max(0, upper)
        return Swift.min(ceiling, Swift.max(0, value.addingClamped(delta)))
    }

    private func money(_ minorUnits: Int) -> String {
        Money(minorUnits: minorUnits, currencyCode: currencyCode).formatted(locale: locale, showsFraction: false)
    }
}
