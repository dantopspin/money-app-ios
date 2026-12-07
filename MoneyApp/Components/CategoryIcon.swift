import SwiftUI

/// Round symbol badge used at the start of payment and bill rows.
struct CategoryIcon: View {
    let systemImage: String
    var tint: Color = Palette.violetText
    var fill: Color = Palette.lavender
    @ScaledMetric(relativeTo: .body) private var tileSize: CGFloat = Metrics.rowIconSize

    var body: some View {
        let size = min(tileSize, 56)
        Image.app(systemImage)
            .font(.body)
            .dynamicTypeSize(...DynamicTypeSize.accessibility3)
            .foregroundStyle(tint)
            .frame(width: size, height: size)
            .background(fill, in: .circle)
            .accessibilityHidden(true)
    }
}
