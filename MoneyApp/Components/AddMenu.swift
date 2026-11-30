import SwiftUI

/// The + in the tab bar's trailing circle opens this: a glass bar that grows up
/// out of the + with Type it, Say it and Snap it, nearest first. Tap outside, or
/// pick one, and it folds back down.
///
/// The three icons are one piece of glass (`glassEffectUnion`); their labels are
/// separate pills. All of it shares one container, spaced so the bar grows out
/// of the button rather than fading in.
struct AddMenu: View {
    @Binding var isOpen: Bool
    let onPick: @MainActor (CaptureMode) -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Namespace private var glass

    /// Snap at the top, Type nearest the +: the one you use most is closest.
    private let modes: [CaptureMode] = [.snap, .say, .type]

    var body: some View {
        ZStack(alignment: .bottomTrailing) {
            if isOpen {
                Button {
                    isOpen = false
                } label: {
                    Palette.ink.opacity(0.22)
                        .ignoresSafeArea()
                }
                .buttonStyle(.plain)
                .accessibilityLabel(Text("Close"))
                .transition(.opacity)

                GlassEffectContainer(spacing: 24) {
                    VStack(alignment: .trailing, spacing: 12) {
                        ForEach(modes) { mode in
                            row(mode)
                        }
                    }
                }
                .padding(.trailing, 16)
                // Sits just above the tab bar, over the + circle.
                .padding(.bottom, 72)
                .transition(reduceMotion ? .opacity : .scale(scale: 0.3, anchor: .bottomTrailing).combined(with: .opacity))
                .accessibilityElement(children: .contain)
                .accessibilityLabel(Text("Add a payment"))
                .accessibilityAction(.escape) { isOpen = false }
            }
        }
        .animation(.appSnappy, value: isOpen)
        .haptic(.impact(weight: .light), trigger: isOpen)
    }

    private func row(_ mode: CaptureMode) -> some View {
        Button {
            isOpen = false
            onPick(mode)
        } label: {
            HStack(spacing: 12) {
                Text(mode.title)
                    .font(.rowTitle)
                    .foregroundStyle(Palette.ink)
                    .padding(.horizontal, 16)
                    .frame(minHeight: 50)
                    .glassEffect(.regular.interactive(), in: .capsule)
                Image.app(mode.systemImage)
                    .font(.title3)
                    .foregroundStyle(mode == .type ? Palette.inkInverse : Palette.ink)
                    .frame(width: 50, height: 50)
                    .glassEffect(mode == .type ? .regular.tint(Palette.violetText).interactive() : .regular.interactive(), in: .circle)
                    .glassEffectUnion(id: "icons", namespace: glass)
                    .accessibilityHidden(true)
            }
        }
        .buttonStyle(.pressable)
    }
}
