import SwiftUI

extension ContainerValues {
    /// Where a row's divider starts. Rows with an icon start it after the icon,
    /// like inset-grouped lists. Set with `.containerValue(\.dividerInset, 0)`.
    @Entry var dividerInset: Double = Metrics.groupedHorizontal + Metrics.textLeadingInset
}

/// A bone-coloured rounded card that lays out whatever rows it's given, with
/// dividers between them, so callers never place dividers by hand.
/// Shows `empty` when it's given no rows.
struct GroupedCard<Content: View, Empty: View>: View {
    @ViewBuilder let content: Content
    @ViewBuilder let empty: Empty

    var body: some View {
        Group(subviews: content) { rows in
            VStack(spacing: 0) {
                if rows.isEmpty {
                    empty
                } else {
                    ForEach(rows) { row in
                        row
                        if row.id != rows.last?.id {
                            Divider()
                                .padding(.leading, row.containerValues.dividerInset)
                        }
                    }
                }
            }
            .padding(.vertical, Metrics.rowTextSpacing)
            .background(Palette.paper, in: .rect(cornerRadius: Metrics.cardRadius))
        }
    }
}

extension GroupedCard where Empty == EmptyView {
    init(@ViewBuilder content: () -> Content) {
        self.content = content()
        self.empty = EmptyView()
    }
}
