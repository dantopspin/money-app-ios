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
                .buttonStyle(.pressableActionUndimmed)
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
        .koppiGlassProminentButton()
        .tint(Palette.ink)
        .foregroundStyle(Palette.inkInverse)
        .controlSize(.large)
        .modifier(PrimaryControlElevation())
    }
}

#Preview {
    VStack(spacing: 12) {
        PrimaryActionButton("Save payment") { }
        PrimaryActionButton("Enter an amount", isEnabled: false) { }
    }
    .padding()
}


/// Keep native glass feedback and presentation semantics intact. A restrained
/// ambient shadow separates only enabled primary controls from the canvas.
struct PrimaryControlElevation: ViewModifier {
    @Environment(\.colorScheme) private var scheme

    func body(content: Content) -> some View {
        content.shadow(color: Palette.obsidian.opacity(scheme == .dark ? 0.20 : 0.10), radius: 4, y: 2)
    }
}
