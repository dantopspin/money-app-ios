import SwiftUI

/// Big number keypad with an optional calculator column (+ − × ÷).
/// Keys stretch to the space available (44 pt minimum), so it fits an
/// iPhone SE and fills an iPhone Pro Max.
struct Keypad: View {
    let allowsDecimal: Bool
    var showsOperators = true
    var compact = false
    var showsEquals = false
    var equalsEnabled = true
    /// Digit keys' fill: Bone on a white page, Paper on the Add sheet's grey ground.
    var keyFill: Color = Palette.bone
    let onKey: @MainActor (AmountInput.Key) -> Void
    @Environment(\.locale) private var locale
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    private var maxKeyHeight: CGFloat? {
        compact && dynamicTypeSize.isAccessibilitySize ? nil : (compact ? 54 : 64)
    }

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
        Grid(horizontalSpacing: 8, verticalSpacing: compact ? 6 : 8) {
            ForEach(digitRows.indices, id: \.self) { row in
                GridRow {
                    ForEach(digitRows[row], id: \.self) { key in
                        KeypadKeyButton(
                            key: key,
                            decimalSeparator: decimalSeparator,
                            isEnabled: key != .decimal || allowsDecimal,
                            style: .digit,
                            keyFill: keyFill,
                            maxKeyHeight: maxKeyHeight
                        ) {
                            onKey(key)
                        }
                    }
                    if showsOperators {
                        KeypadKeyButton(key: operators[row], decimalSeparator: decimalSeparator, isEnabled: true, style: .operation, keyFill: keyFill, maxKeyHeight: maxKeyHeight) {
                            onKey(operators[row])
                        }
                        .gridColumnAlignment(.trailing)
                    }
                }
            }
            if showsOperators && showsEquals {
                GridRow {
                    Button { onKey(.equals) } label: {
                        Text("=")
                            .font(.rowValue)
                            .foregroundStyle(Palette.violetText)
                            .frame(maxWidth: .infinity, minHeight: Metrics.minTapTarget)
                            .background(Palette.lavender, in: .rect(cornerRadius: Metrics.tileRadius))
                    }
                    .buttonStyle(.pressable)
                    .disabled(!equalsEnabled)
                    .opacity(equalsEnabled ? 1 : 0.45)
                    .accessibilityLabel(Text("Equals"))
                    .gridCellColumns(4)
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
    let maxKeyHeight: CGFloat?
    let action: @MainActor () -> Void

    var body: some View {
        Button(action: action) {
            label
                .font(style == .digit ? .medeo(28, weight: .medium, relativeTo: .title) : .medeo(24, weight: .medium, relativeTo: .title2))
                .frame(maxWidth: style == .digit ? .infinity : 64, minHeight: Metrics.minTapTarget, maxHeight: maxKeyHeight)
                .frame(minWidth: style == .operation ? Metrics.minTapTarget : nil)
                .background(style == .digit ? keyFill : Palette.lavender, in: .rect(cornerRadius: Metrics.tileRadius))
                .contentShape(.rect(cornerRadius: Metrics.tileRadius))
        }
        .buttonStyle(PressableButtonStyle(pressedScale: 0.94))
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
        case .equals:
            Text("=").accessibilityLabel(Text("Equals"))
        case .operation(let op):
            Text(verbatim: op.symbol)
                .accessibilityLabel(Text(op.accessibilityName))
        }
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
