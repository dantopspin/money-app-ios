import SwiftUI

struct InsightTile: View {
    let title: LocalizedStringResource
    let value: String
    let detail: LocalizedStringResource
    let systemImage: String

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Label { Text(title) } icon: { Image.app(systemImage) }
                .font(.rowDetail)
                .foregroundStyle(Palette.iron)
                .lineLimit(1)
            Spacer(minLength: 0)
            Text(value)
                .font(.tileValue)
                .foregroundStyle(Palette.ink)
                .lineLimit(1)
                .minimumScaleFactor(0.5)
            Text(detail)
                .font(.caption)
                .foregroundStyle(Palette.iron)
                .lineLimit(2)
        }
        .padding()
        .frame(maxWidth: .infinity, minHeight: 130, alignment: .leading)
        .background(Palette.paper, in: .rect(cornerRadius: Metrics.cardRadius))
        .accessibilityElement(children: .combine)
    }
}
