import SwiftUI

struct InsightTile: View {
    let title: LocalizedStringResource
    let value: String
    let detail: LocalizedStringResource
    let systemImage: String
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Label { Text(title) } icon: { Image.app(systemImage).frame(width: 24) }
                .font(.rowDetail)
                .foregroundStyle(Palette.iron)
                .lineLimit(dynamicTypeSize.isAccessibilitySize ? nil : 2)
            Spacer(minLength: 0)
            Text(value)
                .font(.tileValue)
                .foregroundStyle(Palette.ink)
                .lineLimit(dynamicTypeSize.isAccessibilitySize ? nil : 1)
                .minimumScaleFactor(dynamicTypeSize.isAccessibilitySize ? 1 : 0.7)
            Text(detail)
                .font(.caption)
                .foregroundStyle(Palette.iron)
                .lineLimit(dynamicTypeSize.isAccessibilitySize ? nil : 2)
        }
        .padding()
        .frame(maxWidth: .infinity, minHeight: 130, alignment: .leading)
        .background(Palette.paper, in: .rect(cornerRadius: Metrics.cardRadius))
        .accessibilityElement(children: .combine)
    }
}
