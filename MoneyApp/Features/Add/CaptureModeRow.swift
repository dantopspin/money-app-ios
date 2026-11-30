import SwiftUI

/// Type it · Say it · Snap it. One dark glass "selection" moves between the
/// three: tap Say it and it flows over while the voice sheet comes up, then
/// flows back to Type it when the sheet closes. The other buttons are plain
/// interactive glass. All of them share one container so the shapes can merge.
struct CaptureModeRow: View {
    let active: CaptureMode
    let onSelect: @MainActor (CaptureMode) -> Void
    @Namespace private var glass

    var body: some View {
        GlassEffectContainer(spacing: 8) {
            HStack(spacing: 8) {
                ForEach(CaptureMode.allCases) { mode in
                    CaptureModeButton(mode: mode, isActive: active == mode, namespace: glass) {
                        onSelect(mode)
                    }
                }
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
    let namespace: Namespace.ID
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
        .background {
            if isActive {
                // The same ID on whichever button is active, so the glass morphs across.
                Color.clear
                    .glassEffect(.regular.tint(Palette.ink).interactive(), in: .capsule)
                    .glassEffectID("selection", in: namespace)
            }
        }
        // The active button's own glass steps aside so the dark one isn't washed out.
        .glassEffect(isActive ? .identity : .regular.interactive(), in: .capsule)
        .glassEffectID(mode, in: namespace)
        .accessibilityAddTraits(isActive ? .isSelected : [])
    }
}
