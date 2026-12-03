import SwiftUI

/// Round symbol badge used at the start of payment and bill rows.
struct CategoryIcon: View {
    let systemImage: String
    var tint: Color = Palette.violetText
    var fill: Color = Palette.lavender

    var body: some View {
        Image.app(systemImage)
            .font(.body)
            .foregroundStyle(tint)
            .frame(width: 36, height: 36)
            .background(fill, in: .circle)
            .accessibilityHidden(true)
    }
}
