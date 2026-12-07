import SwiftUI

/// Type it, Say it and Snap it, growing up out of the + in the tab bar.
/// The three icons are one piece of glass (`glassEffectUnion`); their labels are
/// separate pills to the left. Its glass stays independent of the solid close button.
struct AddMenuItems: View {
    /// Glass identities are local to the menu surfaces; the close button is not a source.
    @Environment(PurchaseManager.self) private var purchases
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    let glass: Namespace.ID
    let onPick: @MainActor (CaptureMode) -> Void

    /// Snap at the top, Type nearest the +: the one you use most is closest.
    private let modes: [CaptureMode] = [.snap, .say, .type]
    /// VoiceOver lands on Type it when the menu opens, not back on the page behind.
    @AccessibilityFocusState private var focused: CaptureMode?

    var body: some View {
        GlassEffectContainer(spacing: 8) {
            VStack(alignment: .trailing, spacing: 12) {
                ForEach(modes) { mode in
                    Button {
                        onPick(mode)
                    } label: {
                        HStack(spacing: 12) {
                            Text(mode == .snap && !purchases.isPro ? "Snap it · Pro" : mode.title)
                                .font(.rowTitle)
                                .foregroundStyle(Palette.ink)
                                .lineLimit(1)
                                .padding(.horizontal, 16)
                                .frame(minHeight: 50)
                                .fixedSize()
                                .koppiFunctionalSurface(interactive: true)
                            Image.app(mode.systemImage)
                                .font(.title3)
                                .foregroundStyle(mode == .type ? Palette.inkInverse : Palette.ink)
                                .frame(width: 50, height: 50)
                                .background {
                                    if mode == .type { Circle().fill(Palette.violetText) }
                                }
                                .padding(.horizontal, 6)
                                .modifier(AddMenuIconSurface(glass: glass, mode: mode, staticSurface: reduceMotion || reduceTransparency || dynamicTypeSize.isAccessibilitySize))
                                .accessibilityHidden(true)
                        }
                    }
                    .buttonStyle(.pressable)
                    .accessibilityFocused($focused, equals: mode)
                }
            }
        }
        .onAppear { focused = .type }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(Text("Add a payment"))
    }
}

private struct AddMenuIconSurface: ViewModifier {
    let glass: Namespace.ID
    let mode: CaptureMode
    let staticSurface: Bool

    @ViewBuilder
    func body(content: Content) -> some View {
        if staticSurface {
            content.koppiFunctionalSurface(interactive: true)
        } else {
            content.glassEffect(.regular.interactive(), in: .capsule)
                .glassEffectUnion(id: "icons", namespace: glass)
                .glassEffectID("menu.icon.\(mode.rawValue)", in: glass)
        }
    }
}
