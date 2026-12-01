import SwiftUI

/// Big number keypad with an optional calculator column (+ − × ÷).
/// Keys stretch to the space available (44 pt minimum), so it fits an
/// iPhone SE and fills an iPhone Pro Max.
struct Keypad: View {
    let allowsDecimal: Bool
    var showsOperators = true
    /// Digit keys' fill: Bone on a white page, Paper on the Add sheet's grey ground.
    var keyFill: Color = Palette.bone
    let onKey: @MainActor (AmountInput.Key) -> Void
    @Environment(\.locale) private var locale

    private let digitRows: [[AmountInput.Key]] = [
        [.digit(1), .digit(2), .digit(3)],
        [.digit(4), .digit(5), .digit(6)],
        [.digit(7), .digit(8), .digit(9)],
        [.decimal, .digit(0), .delete],
    ]

    private let operators: [AmountInput.Key] = [
        .operation(.add), .operation(.subtract), .operation(.multiply), .operation(.divide),
    ]

    var body: some View {
        Grid(horizontalSpacing: 8, verticalSpacing: 8) {
            ForEach(digitRows.indices, id: \.self) { row in
                GridRow {
                    ForEach(digitRows[row], id: \.self) { key in
                        KeypadKeyButton(
                            key: key,
                            decimalSeparator: decimalSeparator,
                            isEnabled: key != .decimal || allowsDecimal,
                            style: .digit,
                            keyFill: keyFill
                        ) {
                            onKey(key)
                        }
                    }
                    if showsOperators {
                        KeypadKeyButton(key: operators[row], decimalSeparator: decimalSeparator, isEnabled: true, style: .operation, keyFill: keyFill) {
                            onKey(operators[row])
                        }
                        .gridColumnAlignment(.trailing)
                    }
                }
            }
        }
    }

    private var decimalSeparator: String {
        locale.decimalSeparator ?? "."
    }
}

private struct KeypadKeyButton: View {
    enum Style { case digit, operation }

    let key: AmountInput.Key
    let decimalSeparator: String
    let isEnabled: Bool
    let style: Style
    /// The digit keys' fill, from `Keypad.keyFill`.
    let keyFill: Color
    let action: @MainActor () -> Void

    var body: some View {
        Button(action: action) {
            label
                .font(style == .digit ? .medeo(28, weight: .medium, relativeTo: .title) : .medeo(24, weight: .medium, relativeTo: .title2))
                .frame(maxWidth: style == .digit ? .infinity : 64, minHeight: Metrics.minTapTarget, maxHeight: 64)
                .frame(minWidth: style == .operation ? Metrics.minTapTarget : nil)
                .contentShape(.rect(cornerRadius: Metrics.tileRadius))
        }
        .buttonStyle(KeypadKeyStyle(
            fill: style == .digit ? keyFill : Palette.lavender,
            pressedOverlay: style == .digit ? Palette.ink.opacity(0.08) : Palette.violet.opacity(0.14)
        ))
        .foregroundStyle(style == .digit ? Palette.ink : Palette.violetText)
        .disabled(!isEnabled)
        .opacity(isEnabled ? 1 : 0)
        .buttonRepeatBehavior(key == .delete ? .enabled : .disabled)
    }

    @ViewBuilder
    private var label: some View {
        switch key {
        case .digit(let digit):
            Text(digit, format: .number)
        case .decimal:
            Text(verbatim: decimalSeparator)
                .accessibilityLabel(Text("Decimal point"))
        case .delete:
            Label("Delete", systemImage: "delete.left")
                .labelStyle(.iconOnly)
        case .operation(let op):
            Text(verbatim: op.symbol)
                .accessibilityLabel(Text(op.accessibilityName))
        }
    }
}

private struct KeypadKeyStyle: ButtonStyle {
    let fill: Color
    let pressedOverlay: Color
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .background {
                RoundedRectangle(cornerRadius: Metrics.tileRadius)
                    .fill(fill)
                    .overlay {
                        RoundedRectangle(cornerRadius: Metrics.tileRadius)
                            .fill(pressedOverlay)
                            .opacity(configuration.isPressed ? 1 : 0)
                    }
            }
            .scaleEffect(configuration.isPressed && !reduceMotion ? 0.94 : 1)
            .animation(reduceMotion ? nil : .appSmooth, value: configuration.isPressed)
    }
}

private extension AmountInput.Operator {
    var accessibilityName: LocalizedStringResource {
        switch self {
        case .add: "Plus"
        case .subtract: "Minus"
        case .multiply: "Times"
        case .divide: "Divided by"
        }
    }
}
