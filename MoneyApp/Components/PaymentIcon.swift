import SwiftUI

/// The tile at the start of a payment row. Its colour says which way the money went:
/// red tint for money out, green for money in, lavender for a move between your cards.
/// The glyph is the category's; with no category yet (`.other`) it's the direction arrow.
/// Colour is never the only cue: the amount carries − or + beside it.
struct PaymentIcon: View {
    let kind: Payment.Kind
    let category: SpendCategory
    var custom: CustomCategory? = nil
    @ScaledMetric(relativeTo: .body) private var tileSize: CGFloat = Metrics.rowIconSize

    var body: some View {
        let size = min(tileSize, 56)
        Image.app(symbol)
            .font(.body)
            .dynamicTypeSize(...DynamicTypeSize.accessibility3)
            .foregroundStyle(tint)
            .frame(width: size, height: size)
            .background(fill, in: .rect(cornerRadius: Metrics.iconTileRadius))
            .accessibilityHidden(true)
    }

    private var symbol: String {
        if let custom { return custom.systemImage }
        guard category == .other else { return category.systemImage }
        return switch kind {
        case .moneyOut: "arrow.up.right"
        case .moneyIn: "arrow.down.left"
        case .move: "arrow.left.arrow.right"
        }
    }

    private var tint: Color {
        if let custom { return custom.tint.color }
        return switch kind {
        case .moneyOut: Palette.over
        case .moneyIn: Palette.ok
        case .move: Palette.violetText
        }
    }

    private var fill: Color {
        if custom != nil { return Palette.paper }
        return switch kind {
        case .moneyOut: Palette.over.opacity(0.13)
        case .moneyIn: Palette.ok.opacity(0.18)
        case .move: Palette.lavender
        }
    }
}
