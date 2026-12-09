import SwiftUI

/// Responsive layout helpers for iPad (portrait, landscape, multitasking, window resizing).
/// Leaves compact (iPhone / narrow split view) layouts 100% untouched.
struct AdaptiveTwoColumn<Leading: View, Trailing: View>: View {
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    var spacing: CGFloat = Metrics.sectionSpacing
    var maxWidth: CGFloat = 1040
    @ViewBuilder var leading: () -> Leading
    @ViewBuilder var trailing: () -> Trailing

    var body: some View {
        if horizontalSizeClass == .regular {
            HStack(alignment: .top, spacing: spacing * 1.25) {
                VStack(alignment: .leading, spacing: spacing) {
                    leading()
                }
                .frame(maxWidth: .infinity, alignment: .topLeading)

                VStack(alignment: .leading, spacing: spacing) {
                    trailing()
                }
                .frame(maxWidth: .infinity, alignment: .topLeading)
            }
            .frame(maxWidth: maxWidth)
            .frame(maxWidth: .infinity)
        } else {
            VStack(alignment: .leading, spacing: spacing) {
                leading()
                trailing()
            }
        }
    }
}

private struct ReadableContentWidthModifier: ViewModifier {
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    let maxWidth: CGFloat

    func body(content: Content) -> some View {
        if horizontalSizeClass == .regular {
            content
                .frame(maxWidth: maxWidth)
                .frame(maxWidth: .infinity)
        } else {
            content
        }
    }
}

extension View {
    /// Constrains single-column views on regular width (iPad) without affecting compact iPhone layouts.
    func readableContentWidth(_ maxWidth: CGFloat = 820) -> some View {
        modifier(ReadableContentWidthModifier(maxWidth: maxWidth))
    }
}
