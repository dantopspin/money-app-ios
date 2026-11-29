import SwiftUI

/// "What can you say?" — real sentences the parser understands.
struct VoiceExamples: View {
    var body: some View {
        VStack(alignment: .leading, spacing: Metrics.rowSpacing) {
            SectionHeader(title: "What you can say")
            VStack(alignment: .leading, spacing: 10) {
                example("arrow.up.right", "Coffee 4.50")
                example("arrow.down.left", "Salary 2000")
                example("repeat", "Netflix 10.99 every month")
                example("square.stack", "Lunch 9, taxi 12 and parking 3")
            }
            .padding()
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Palette.bone, in: .rect(cornerRadius: Metrics.cardRadius))
        }
    }

    private func example(_ systemImage: String, _ text: LocalizedStringResource) -> some View {
        Label {
            Text(text).italic()
        } icon: {
            Image(systemName: systemImage)
                .foregroundStyle(Palette.violetText)
        }
        .font(.rowDetail)
    }
}
