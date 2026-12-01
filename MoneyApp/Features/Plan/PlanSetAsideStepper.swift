import SwiftUI

/// Under the split bar: − and + move Put aside one step, for anyone who'd rather
/// not drag, and the amount in the middle reads out what's set.
struct PlanSetAsideStepper: View {
    let setAside: Int
    let maxSetAside: Int
    let step: Int
    let currencyCode: String
    let onCommit: @MainActor (Int) -> Void

    @Environment(\.locale) private var locale

    var body: some View {
        HStack(spacing: 8) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Put aside")
                    .font(.rowTitle)
                    .foregroundStyle(Palette.ink)
                Text("\(money(step)) a step")
                    .font(.rowDetail)
                    .foregroundStyle(Palette.iron)
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            roundButton("Put aside less", symbol: "minus", action: less)
                .disabled(setAside <= 0)
            Text(money(setAside))
                .font(.sectionTitle)
                .monospacedDigit()
                .rollingNumber(setAside)
                .frame(minWidth: 56)
                .accessibilityLabel(Text("Put aside \(money(setAside))"))
            roundButton("Put aside more", symbol: "plus", action: more)
                .disabled(setAside >= maxSetAside)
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
        .buttonRepeatBehavior(.enabled)
    }

    private func less() {
        onCommit(max(0, setAside.subtractingClamped(step)))
    }

    private func more() {
        onCommit(min(maxSetAside, setAside.addingClamped(step)))
    }

    private func money(_ minorUnits: Int) -> String {
        Money(minorUnits: minorUnits, currencyCode: currencyCode).formatted(locale: locale, showsFraction: false)
    }
}
