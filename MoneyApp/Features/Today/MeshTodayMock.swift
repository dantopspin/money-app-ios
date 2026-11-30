#if DEBUG
import SwiftUI

/// Design exploration only (debug builds, never shipped): Today with a real
/// `MeshGradient` behind frosted material panels, like Dan's reference.
/// CI shows it with `-meshVariant 1|2|3`. Raw colours are on purpose here:
/// these are candidate palettes, not tokens yet.
struct MeshTodayMock: View {
    let variant: Int
    @Environment(MoneyStore.self) private var store
    @State private var raised: CardFilter?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                header
                heroPanel
                TodayCardStack(cards: store.cardSummaries, raised: $raised, onNewCard: {}, onEdit: { _ in })
                    .padding(.horizontal, 4)
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 40)
        }
        .scrollIndicators(.hidden)
        .background { MeshBackground(variant: variant).ignoresSafeArea() }
    }

    private var header: some View {
        HStack {
            circle("person")
            Spacer()
            HStack(spacing: 18) {
                Image.app("chart.bar")
                Image.app("tray")
            }
            .font(.title3)
            .padding(.horizontal, 16)
            .frame(height: 44)
            .frostedPanel(radius: 22)
        }
        .padding(.top, 4)
    }

    private func circle(_ icon: String) -> some View {
        Image.app(icon)
            .font(.title3)
            .foregroundStyle(Palette.violetText)
            .frame(width: 44, height: 44)
            .frostedPanel(radius: 22)
    }

    private var heroPanel: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Mon 30 Nov · \(store.daysUntilPayday) days to payday")
                    .font(.rowDetail)
                    .foregroundStyle(Palette.iron)
                Spacer()
                Text("On track")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(Color(red: 0.39, green: 0.22, blue: 0.02)) // design-lint: ignore (mock palette)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 4)
                    .background(Color(red: 0.96, green: 0.77, blue: 0.33), in: .capsule) // design-lint: ignore (mock palette)
            }
            TodayAmountView(allowance: store.allowance, currencyCode: store.currencyCode)
            AllowanceCaption(allowance: store.allowance, currencyCode: store.currencyCode, daysUntilPayday: store.daysUntilPayday)
        }
        .padding(20)
        .frostedPanel(radius: 32)
    }
}

/// Three candidate backgrounds, each a 3×3 mesh with gently bent inner points.
private struct MeshBackground: View {
    let variant: Int

    var body: some View {
        MeshGradient(
            width: 3,
            height: 3,
            points: [
                [0, 0], [0.5, 0], [1, 0],
                [0, 0.45], [0.62, 0.52], [1, 0.4],
                [0, 1], [0.45, 1], [1, 1],
            ],
            colors: colors
        )
    }

    private var colors: [Color] {
        let hex: [UInt32] = switch variant {
        // Like the reference: cool blue top-left, warm gold to the right and below.
        case 1: [0xBCD3F0, 0xD9E4F2, 0xEFEFEA, 0xA9C6EA, 0xEEF0F0, 0xF2D88A, 0xC8D6E8, 0xEAD9A6, 0xE6BF5A]
        // Our violet: lavender and soft violet, a peach corner for warmth.
        case 2: [0xDCD5FF, 0xF1EEFF, 0xE4DEFF, 0xC4BAFF, 0xF4F2FF, 0xD9D1FF, 0xB3A6FF, 0xE6DFFF, 0xF6D3BF]
        // Dusk: mint, sand and blush.
        default: [0xCFE7E0, 0xF3EFE6, 0xF6D6C2, 0xBFDDD4, 0xF5F2EC, 0xF0C9BE, 0xB4D4CB, 0xE6E2F0, 0xD5CBEF]
        }
        return hex.map { value in
            Color( // design-lint: ignore (mock palette)
                red: Double((value >> 16) & 0xFF) / 255,
                green: Double((value >> 8) & 0xFF) / 255,
                blue: Double(value & 0xFF) / 255
            )
        }
    }
}

private extension View {
    /// Frosted glass for content panels: system material, a bright top edge
    /// fading out, and a wide soft shadow.
    func frostedPanel(radius: CGFloat) -> some View {
        background(.ultraThinMaterial, in: .rect(cornerRadius: radius)) // design-lint: ignore (mock radius)
            .overlay {
                RoundedRectangle(cornerRadius: radius) // design-lint: ignore (mock radius)
                    .strokeBorder(
                        LinearGradient(colors: [Palette.paper.opacity(0.95), Palette.paper.opacity(0.15)], startPoint: .top, endPoint: .bottom),
                        lineWidth: 1
                    )
            }
            .shadow(color: Palette.ink.opacity(0.10), radius: 24, y: 14)
    }
}
#endif
