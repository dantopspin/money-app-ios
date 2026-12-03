import SwiftUI

/// Chart fills that never rely on colour alone. Each category has its own colour
/// and, with Settings → Accessibility → Differentiate Without Color on, its own
/// pattern too. The legend shows the same swatch.
///
/// Patterns are small tiles drawn once with `ImageRenderer` and tiled with the
/// documented `ShapeStyle.image(_:scale:)`, which Swift Charts accepts like any style.
@MainActor
enum ChartStyle {
    enum Pattern: CaseIterable {
        case solid, diagonal, dots, checker, horizontal, crosshatch, vertical
    }

    static func color(for category: SpendCategory, custom: CustomCategory? = nil) -> Color {
        if let custom { return custom.tint.color }
        return switch category {
        case .groceries: Card.Tint.mint.background
        case .eatingOut: Palette.care
        case .transport: Card.Tint.ocean.background
        case .home: Palette.iron
        case .bills: Palette.obsidian
        case .fun: Card.Tint.berry.background
        case .health: Palette.over
        case .shopping: Palette.violet
        case .income, .refund, .gift: Palette.ok
        case .other: Palette.ash
        case .custom: Palette.violetText
        }
    }

    static func pattern(for category: SpendCategory) -> Pattern {
        let all = SpendCategory.allCases
        let index = all.firstIndex(of: category) ?? category.rawValue.utf8.reduce(0) { ($0 + Int($1)) % Pattern.allCases.count }
        return Pattern.allCases[index % Pattern.allCases.count]
    }

    /// The fill for a category, patterned when colour mustn't carry the meaning alone.
    static func fill(for category: SpendCategory, withoutColor: Bool, scheme: ColorScheme, custom: CustomCategory? = nil) -> AnyShapeStyle {
        fill(color: color(for: category, custom: custom), pattern: withoutColor ? pattern(for: category) : .solid, scheme: scheme)
    }

    static func fill(color: Color, pattern: Pattern, scheme: ColorScheme) -> AnyShapeStyle {
        guard pattern != .solid, let tile = tile(color: color, pattern: pattern, scheme: scheme) else {
            return AnyShapeStyle(color)
        }
        return AnyShapeStyle(.image(tile, scale: 1))
    }

    // MARK: Tiles

    private static var cache: [String: Image] = [:]
    private static let tileSize = 8.0

    private static func tile(color: Color, pattern: Pattern, scheme: ColorScheme) -> Image? {
        let key = "\(color.description)-\(pattern)-\(scheme)"
        if let cached = cache[key] { return cached }

        let renderer = ImageRenderer(content: PatternTile(color: color, pattern: pattern, size: tileSize)
            .environment(\.colorScheme, scheme))
        renderer.scale = 3
        guard let cgImage = renderer.cgImage else { return nil }
        let image = Image(decorative: cgImage, scale: 3)
        cache[key] = image
        return image
    }
}

/// One 8 × 8 pt repeating tile: the colour at full strength for the marks, and a
/// lighter wash of the same colour underneath so the area still reads as a block.
private struct PatternTile: View {
    let color: Color
    let pattern: ChartStyle.Pattern
    let size: Double

    var body: some View {
        Canvas { context, canvasSize in
            let rect = CGRect(origin: .zero, size: canvasSize)
            context.fill(Path(rect), with: .color(color.opacity(0.35)))
            let ink = GraphicsContext.Shading.color(color)
            let s = canvasSize.width
            var path = Path()
            switch pattern {
            case .solid:
                path.addRect(rect)
            case .diagonal:
                path.move(to: CGPoint(x: 0, y: s)); path.addLine(to: CGPoint(x: s, y: 0))
                path.move(to: CGPoint(x: -s / 2, y: s / 2)); path.addLine(to: CGPoint(x: s / 2, y: -s / 2))
                path.move(to: CGPoint(x: s / 2, y: s * 1.5)); path.addLine(to: CGPoint(x: s * 1.5, y: s / 2))
                context.stroke(path, with: ink, lineWidth: 1.6)
                return
            case .dots:
                path.addEllipse(in: CGRect(x: s / 2 - 1.6, y: s / 2 - 1.6, width: 3.2, height: 3.2))
            case .checker:
                path.addRect(CGRect(x: 0, y: 0, width: s / 2, height: s / 2))
                path.addRect(CGRect(x: s / 2, y: s / 2, width: s / 2, height: s / 2))
            case .horizontal:
                path.addRect(CGRect(x: 0, y: s / 2 - 0.9, width: s, height: 1.8))
            case .vertical:
                path.addRect(CGRect(x: s / 2 - 0.9, y: 0, width: 1.8, height: s))
            case .crosshatch:
                path.addRect(CGRect(x: 0, y: s / 2 - 0.7, width: s, height: 1.4))
                path.addRect(CGRect(x: s / 2 - 0.7, y: 0, width: 1.4, height: s))
            }
            context.fill(path, with: ink)
        }
        .frame(width: size, height: size)
    }
}
