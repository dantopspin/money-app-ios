import SwiftUI

/// Type it · Say it · Snap it. Type is the default (the keypad below is already open).
/// These are controls, so they're Liquid Glass and merge inside one container.
struct CaptureModeRow: View {
    let onSay: @MainActor () -> Void
    let onSnap: @MainActor () -> Void

    var body: some View {
        GlassEffectContainer(spacing: 8) {
            HStack(spacing: 8) {
                CaptureModeButton(title: "Type it", systemImage: "keyboard", isSelected: true) { }
                CaptureModeButton(title: "Say it", systemImage: "mic", isSelected: false, action: onSay)
                CaptureModeButton(title: "Snap it", systemImage: "camera", isSelected: false, action: onSnap)
            }
        }
    }
}

private struct CaptureModeButton: View {
    let title: LocalizedStringResource
    let systemImage: String
    let isSelected: Bool
    let action: @MainActor () -> Void

    var body: some View {
        Button(action: action) {
            Label(title, systemImage: systemImage)
                .font(.medeo(15, weight: .semibold, relativeTo: .subheadline))
                .labelStyle(.titleAndIcon)
                .frame(maxWidth: .infinity, minHeight: Metrics.minTapTarget)
        }
        .buttonStyle(.pressable)
        .foregroundStyle(isSelected ? Palette.inkInverse : Palette.ink)
        .glassEffect(isSelected ? .regular.tint(Palette.ink).interactive() : .regular.interactive(), in: .capsule)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}
