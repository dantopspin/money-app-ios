import SwiftUI

/// The one setup step worth a card of its own: a Shortcuts automation that logs
/// every Apple Pay payment as it happens. Steps stay visible; the button opens Shortcuts.
struct CatchApplePayCard: View {
    @Environment(\.openURL) private var openURL

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .top, spacing: 14) {
                Image.app("wave.3.right")
                    .font(.title3)
                    .frame(width: Metrics.minTapTarget, height: Metrics.minTapTarget)
                    .background(Palette.onObsidian.opacity(0.1), in: .rect(cornerRadius: Metrics.tileRadius))
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 4) {
                    Text("Catch Apple Pay payments")
                        .font(.rowValue)
                    Text("In Shortcuts: Automation → Transaction, then add “Catch an Apple Pay payment” with Amount and Merchant.")
                        .font(.rowDetail)
                        .lineHeight(.multiple(factor: Metrics.readingLineHeight))
                        .opacity(0.8)
                }
            }
            Button {
                if let url = URL(string: "shortcuts://") { openURL(url) }
            } label: {
                Text("Open Shortcuts")
                    .font(.buttonLabel)
                    .frame(maxWidth: .infinity, minHeight: Metrics.minTapTarget)
                    .foregroundStyle(Palette.onObsidianFill)
                    .background(Palette.onObsidian, in: .capsule)
            }
            .buttonStyle(.pressable)
        }
        .padding(18)
        .foregroundStyle(Palette.onObsidian)
        .background(Palette.obsidian, in: .rect(cornerRadius: Metrics.cardRadius))
    }
}
