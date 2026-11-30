import SwiftUI

/// Type it · Say it · Snap it. One dark glass "selection" slides between the
/// three: tap Say it and it moves over while the voice sheet comes up, then back
/// to Type it when the sheet closes. The other buttons are plain interactive glass.
///
/// The selection is one view that follows the active button with
/// `matchedGeometryEffect`. Glass morphing (`glassEffectID`) only flows between
/// shapes within the container's spacing; past that it fades in place, so at this
/// row's gaps the selection would blink rather than slide. Spacing 8 with 8-point
/// gaps keeps the three buttons as separate pieces of glass (they merge at about
/// twice the gap).
struct CaptureModeRow: View {
    let active: CaptureMode
    let onSelect: @MainActor (CaptureMode) -> Void
    @Namespace private var selection

    var body: some View {
        GlassEffectContainer(spacing: 8) {
            HStack(spacing: 8) {
                ForEach(CaptureMode.allCases) { mode in
                    CaptureModeButton(mode: mode, isActive: active == mode) {
                        onSelect(mode)
                    }
                    .matchedGeometryEffect(id: mode, in: selection)
                }
            }
            .background {
                Color.clear
                    .glassEffect(.regular.tint(Palette.ink).interactive(), in: .capsule)
                    .matchedGeometryEffect(id: active, in: selection, isSource: false)
            }
        }
        // A state change on screen: ≤ 300 ms, no bounce, interruptible.
        .animation(.appSmooth, value: active)
        .haptic(.selection, trigger: active)
    }
}

private struct CaptureModeButton: View {
    let mode: CaptureMode
    let isActive: Bool
    let action: @MainActor () -> Void

    var body: some View {
        Button(action: action) {
            Label { Text(mode.title) } icon: { Image.app(mode.systemImage) }
                .font(.medeo(15, weight: .semibold, relativeTo: .subheadline))
                .labelStyle(.titleAndIcon)
                .frame(maxWidth: .infinity, minHeight: Metrics.minTapTarget)
        }
        .buttonStyle(.pressable)
        .foregroundStyle(isActive ? Palette.inkInverse : Palette.ink)
        // The active button's own glass steps aside so the dark selection isn't washed out.
        .glassEffect(isActive ? .identity : .regular.interactive(), in: .capsule)
        .accessibilityAddTraits(isActive ? .isSelected : [])
    }
}
