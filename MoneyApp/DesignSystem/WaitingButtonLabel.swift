import SwiftUI

/// The face of a main button that isn't available yet.
///
/// `.glassProminent` paints its own fill when a button is disabled and ignores
/// `tint`, so the result was a flat grey slab at full width and 56 pt — on Add,
/// on the onboarding card step and on the trial screen at once. At that size a
/// solid grey bar reads as a broken build rather than as a button waiting for
/// something.
///
/// Dimming the button's own colour instead only works where that colour is not
/// already dark: 30% of near-black is grey again. So a waiting button is drawn
/// as an outline, which is not a slab at any weight, and keeps the shape and
/// the position of the control it will become. The label says what it is
/// waiting for ("Enter an amount"), and `.disabled` still marks it to VoiceOver.
struct WaitingButtonLabel: View {
    let title: LocalizedStringResource

    var body: some View {
        Text(title)
            .font(.buttonLabel)
            .frame(maxWidth: .infinity, minHeight: Metrics.primaryButtonHeight - 20)
            .padding(.vertical, 10)
            .foregroundStyle(Palette.iron)
            .background {
                Capsule().strokeBorder(Palette.ash, lineWidth: 1)
            }
    }
}

#Preview {
    VStack(spacing: 12) {
        WaitingButtonLabel(title: "Enter an amount")
        WaitingButtonLabel(title: "Next")
    }
    .padding()
    .background(Palette.ground)
}
