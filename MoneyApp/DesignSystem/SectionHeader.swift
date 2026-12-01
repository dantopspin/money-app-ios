import SwiftUI

/// Header for blocks on the scrolling Today page (lists use system section headers).
struct SectionHeader: View {
    let title: LocalizedStringResource
    var detail: LocalizedStringResource?

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .firstTextBaseline) {
                heading.fixedSize(horizontal: true, vertical: false)
                Spacer(minLength: 8)
                if let detail { detailLabel(detail).fixedSize(horizontal: true, vertical: false) }
            }
            VStack(alignment: .leading, spacing: 4) {
                heading
                if let detail { detailLabel(detail) }
            }
        }
    }

    private var heading: some View {
        Text(title)
            .font(.sectionTitle)
            .accessibilityAddTraits(.isHeader)
    }

    private func detailLabel(_ detail: LocalizedStringResource) -> some View {
        Text(detail)
            .font(.rowDetail)
            .foregroundStyle(Palette.iron)
    }
}
