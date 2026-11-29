import SwiftUI

/// Big number keypad. Keys stretch to the space available (44 pt minimum),
/// so it fits an iPhone SE and fills an iPhone Pro Max.
struct Keypad: View {
    let allowsDecimal: Bool
    let onKey: @MainActor (AmountInput.Key) -> Void
    @Environment(\.locale) private var locale

    private let rows: [[AmountInput.Key]] = [
        [.digit(1), .digit(2), .digit(3)],
        [.digit(4), .digit(5), .digit(6)],
        [.digit(7), .digit(8), .digit(9)],
        [.decimal, .digit(0), .delete],
    ]

    var body: some View {
        Grid(horizontalSpacing: 8, verticalSpacing: 8) {
            ForEach(rows.indices, id: \.self) { row in
                GridRow {
                    ForEach(rows[row], id: \.self) { key in
                        KeypadKeyButton(key: key, decimalSeparator: decimalSeparator, isEnabled: key != .decimal || allowsDecimal) {
                            onKey(key)
                        }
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
    let key: AmountInput.Key
    let decimalSeparator: String
    let isEnabled: Bool
    let action: @MainActor () -> Void

    var body: some View {
        Button(action: action) {
            label
                .font(.medeo(28, weight: .medium, relativeTo: .title))
                .frame(maxWidth: .infinity, minHeight: Metrics.minTapTarget, maxHeight: 64)
                .background(Palette.bone, in: .rect(cornerRadius: Metrics.tileRadius))
                .contentShape(.rect(cornerRadius: Metrics.tileRadius))
        }
        .buttonStyle(PressableButtonStyle(pressedScale: 0.94))
        .foregroundStyle(Palette.ink)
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
        }
    }
}
