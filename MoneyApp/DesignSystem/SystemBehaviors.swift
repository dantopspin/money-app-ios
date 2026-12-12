import AppIntents
import SwiftUI

extension View {
    /// Align external edges with the system container's horizontal margins.
    @ViewBuilder
    func containerHorizontalMargins() -> some View {
        if #available(iOS 27.1, *) {
            contentMargins(for: .container, edges: .horizontal)
        } else {
            padding(.horizontal)
        }
    }

    /// Preserve edge-to-edge scrolling on 27.0 as well: its padding belongs to
    /// the content, not to the scroll view's viewport.
    @ViewBuilder
    func containerScrollMargins() -> some View {
        if #available(iOS 27.1, *) {
            contentMargins(for: .container, edges: .horizontal)
        } else {
            contentMargins(.horizontal, 16, for: .scrollContent)
        }
    }

    /// iOS 27 made the scroll-edge effect `.hard` by default. Content screens keep
    /// the softer iOS 26 fade under the navigation bar. No-op on iOS 18.
    @ViewBuilder
    func softTopEdge() -> some View {
        if #available(iOS 26.0, *) {
            scrollEdgeEffectStyle(.soft, for: .top)
        } else {
            self
        }
    }

    /// Soft bottom scroll-edge fade on iOS 26+. No-op on iOS 18.
    @ViewBuilder
    func softBottomEdge() -> some View {
        if #available(iOS 26.0, *) {
            scrollEdgeEffectStyle(.soft, for: .bottom)
        } else {
            self
        }
    }

    /// Swipe actions on rows inside a `ScrollView` (iOS 27+).
    @ViewBuilder
    func koppiSwipeActionsContainer() -> some View {
        if #available(iOS 27.0, *) {
            swipeActionsContainer()
        } else {
            self
        }
    }

    /// For sheets that are a full-width control at the bottom (the Add keypad,
    /// the voice sheet) with only a Cancel action: keep the bar horizontal on
    /// iPhone Duo instead of moving it to a vertical side bar. iOS 27.1+.
    func horizontalBarsOnly() -> some View {
        modifier(HorizontalBarsOnly())
    }

    /// Liquid Glass secondary button on iOS 26+; native capsule bordered button on iOS 18.
    @ViewBuilder
    func koppiGlassButton() -> some View {
        if #available(iOS 26.0, *) {
            buttonStyle(.glass)
        } else {
            buttonStyle(.bordered)
                .buttonBorderShape(.capsule)
        }
    }

    /// Liquid Glass prominent button on iOS 26+; native bordered prominent button on iOS 18.
    @ViewBuilder
    func koppiGlassProminentButton() -> some View {
        if #available(iOS 26.0, *) {
            buttonStyle(.glassProminent)
        } else {
            buttonStyle(.borderedProminent)
        }
    }
}

extension ButtonStyle where Self == PressableButtonStyle {
    /// Finger-down 0.96 press feedback for custom ordinary action buttons using `.appTouchDown`,
    /// preserving protected `PressableButtonStyle.swift` untouched.
    static var pressableAction: PressableButtonStyle {
        PressableButtonStyle(pressedScale: 0.96)
    }

    /// Undimmed variant for custom controls whose disabled drawing already communicates state.
    static var pressableActionUndimmed: PressableButtonStyle {
        PressableButtonStyle(pressedScale: 0.96, dimsWhenDisabled: false)
    }
}

extension View {

    /// Comfortable reading line height: native `.lineHeight(.multiple)` on iOS 26+,
    /// equivalent `.lineSpacing` on iOS 18.
    @ViewBuilder
    func readingLineHeight(_ factor: CGFloat) -> some View {
        if #available(iOS 26.0, *) {
            lineHeight(.multiple(factor: factor))
        } else {
            lineSpacing(max(0, (factor - 1) * 8))
        }
    }

    /// Native `.safeAreaBar` on iOS 26+; `.safeAreaInset` with system bar material on iOS 18.
    @ViewBuilder
    func koppiSafeAreaBar<Content: View>(
        edge: VerticalEdge,
        @ViewBuilder content: () -> Content
    ) -> some View {
        if #available(iOS 26.0, *) {
            safeAreaBar(edge: edge, content: content)
        } else {
            safeAreaInset(edge: edge, spacing: 0) {
                content()
                    .background(.bar)
            }
        }
    }

    /// Native `.navigationSubtitle` on iOS 26+; no-op on iOS 18.
    @ViewBuilder
    func koppiNavigationSubtitle(_ subtitle: String) -> some View {
        if #available(iOS 26.0, *) {
            navigationSubtitle(subtitle)
        } else {
            self
        }
    }

    /// Native `.labelReservedIconWidth` on iOS 26+; no-op on iOS 18.
    @ViewBuilder
    func koppiLabelReservedIconWidth(_ width: CGFloat) -> some View {
        if #available(iOS 26.0, *) {
            labelReservedIconWidth(width)
        } else {
            self
        }
    }

    /// Native symbol draw-on transition on iOS 26+; scale + opacity on iOS 18.
    @ViewBuilder
    func koppiDrawOnTransition() -> some View {
        if #available(iOS 26.0, *) {
            transition(.symbolEffect(.drawOn))
        } else {
            transition(.scale.combined(with: .opacity))
        }
    }

    /// Associates a row with its `PaymentEntity` for Apple Intelligence / Siri on iOS 18.4+.
    @ViewBuilder
    func koppiPaymentEntityIdentifier(_ id: Payment.ID) -> some View {
        if #available(iOS 18.4, *) {
            appEntityIdentifier(EntityIdentifier(for: PaymentEntity.self, identifier: id))
        } else {
            self
        }
    }
}

extension ToolbarContent {
    /// Toolbar-item zoom transition source on iOS 26+; standard transition on iOS 18.
    @ToolbarContentBuilder
    func koppiMatchedTransitionSource(id: some Hashable, in namespace: Namespace.ID) -> some ToolbarContent {
        if #available(iOS 26.0, *) {
            matchedTransitionSource(id: id, in: namespace)
        } else {
            self
        }
    }
}

/// Groups adjacent Liquid Glass surfaces on iOS 26+; transparent wrapper on iOS 18.
struct KoppiGlassEffectContainer<Content: View>: View {
    var spacing: CGFloat = 8
    @ViewBuilder let content: () -> Content

    var body: some View {
        if #available(iOS 26.0, *) {
            GlassEffectContainer(spacing: spacing, content: content)
        } else {
            content()
        }
    }
}

/// Confirmation toolbar button using native `role: .confirm` on iOS 26+ and semibold button on iOS 18.
struct ConfirmToolbarButton<Label: View>: View {
    let action: () -> Void
    @ViewBuilder let label: () -> Label

    init(action: @escaping () -> Void, @ViewBuilder label: @escaping () -> Label) {
        self.action = action
        self.label = label
    }

    var body: some View {
        if #available(iOS 26.0, *) {
            Button(role: .confirm, action: action, label: label)
        } else {
            Button(action: action, label: label)
                .fontWeight(.semibold)
        }
    }
}

extension ConfirmToolbarButton where Label == Text {
    init(_ title: LocalizedStringKey, action: @escaping () -> Void) {
        self.init(action: action) { Text(title) }
    }
}

extension ConfirmToolbarButton where Label == SwiftUI.Label<Text, Image> {
    init(_ title: LocalizedStringKey, systemImage: String, action: @escaping () -> Void) {
        self.init(action: action) {
            SwiftUI.Label(title, systemImage: systemImage)
        }
    }
}

/// Close toolbar button using native `role: .close` on iOS 26+ and standard cancel button on iOS 18.
struct CloseToolbarButton: View {
    let title: LocalizedStringKey
    let action: () -> Void

    init(_ title: LocalizedStringKey = "Close", action: @escaping () -> Void) {
        self.title = title
        self.action = action
    }

    var body: some View {
        if #available(iOS 26.0, *) {
            Button(title, role: .close, action: action)
        } else {
            Button(title, role: .cancel, action: action)
        }
    }
}

extension View {
    /// Circular Liquid Glass mic surface on iOS 26+; `.ultraThinMaterial` / tinted ink circle on iOS 18.
    @ViewBuilder
    func koppiMicGlassSurface(isListening: Bool) -> some View {
        if #available(iOS 26.0, *) {
            glassEffect(isListening ? .regular.tint(Palette.ink).interactive() : .regular.interactive(), in: .circle)
        } else if isListening {
            background(Palette.ink, in: .circle)
        } else {
            background(.ultraThinMaterial, in: .circle)
                .overlay { Circle().strokeBorder(Palette.ash.opacity(0.6), lineWidth: 1).allowsHitTesting(false) }
        }
    }
}

private struct HorizontalBarsOnly: ViewModifier {
    func body(content: Content) -> some View {
        if #available(iOS 27.1, *) {
            content.toolbarVerticalBehavior(.disabled)
        } else {
            content
        }
    }
}

/// A functional floating surface, never a content-card material.
/// Respect Reduce Transparency explicitly while keeping the same silhouette.
/// Falls back to `.ultraThinMaterial` + subtle hairline border on iOS 18.
private struct KoppiFunctionalSurface: ViewModifier {
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    var interactive: Bool

    @ViewBuilder
    func body(content: Content) -> some View {
        if reduceTransparency {
            content.background(Palette.paper, in: .capsule)
                .overlay { Capsule().strokeBorder(Palette.ash, lineWidth: 1).allowsHitTesting(false) }
        } else if #available(iOS 26.0, *) {
            if interactive {
                content.glassEffect(.regular.interactive(), in: .capsule)
            } else {
                content.glassEffect(.regular, in: .capsule)
            }
        } else {
            content.background(.ultraThinMaterial, in: .capsule)
                .overlay { Capsule().strokeBorder(Palette.ash.opacity(0.6), lineWidth: 1).allowsHitTesting(false) }
        }
    }
}

private struct ReduceMotionSymbolEffectsModifier: ViewModifier {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        content.symbolEffectsRemoved(reduceMotion)
    }
}

extension View {
    /// Suppresses decorative SF Symbol animations when Reduce Motion is enabled.
    func respectsReduceMotionSymbolEffects() -> some View {
        modifier(ReduceMotionSymbolEffectsModifier())
    }

    func koppiFunctionalSurface(interactive: Bool = false) -> some View {
        modifier(KoppiFunctionalSurface(interactive: interactive))
    }
}
