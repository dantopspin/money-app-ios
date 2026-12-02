import SwiftUI

/// The one main button per screen: full width, 56 pt, near-black Liquid Glass.
///
/// Not yet available, it stays its own colour at a lower weight. The system's
/// grey fill at this size reads as a broken build rather than as a button
/// waiting for something, and the label already says what it is waiting for
/// ("Enter an amount").
struct PrimaryActionButton: View {
    let title: LocalizedStringResource
    var isEnabled = true
    let action: @MainActor () -> Void

    init(_ title: LocalizedStringResource, isEnabled: Bool = true, action: @escaping @MainActor () -> Void) {
        self.title = title
        self.isEnabled = isEnabled
        self.action = action
    }

    @Environment(\.isEnabled) private var environmentEnabled

    var body: some View {
        ZStack {
            if isEnabled && environmentEnabled {
                available
            } else {
                Button(action: action) {
                    WaitingButtonLabel(title: title)
                }
                // The outline is the sign that it isn't available; fading it as well
                // takes the label to 1.9:1.
                .buttonStyle(.pressableUndimmed)
                .disabled(true)
            }
        }
        .animation(.appSnappy, value: isEnabled && environmentEnabled)
    }

    private var available: some View {
        Button(action: action) {
            Text(title)
                .font(.buttonLabel)
                .frame(maxWidth: .infinity, minHeight: Metrics.primaryButtonHeight - 20)
        }
        .buttonStyle(.glassProminent)
        .tint(Palette.ink)
        .foregroundStyle(Palette.inkInverse)
        .controlSize(.large)
    }
}

#Preview {
    VStack(spacing: 12) {
        PrimaryActionButton("Save payment") { }
        PrimaryActionButton("Enter an amount", isEnabled: false) { }
    }
    .padding()
}
