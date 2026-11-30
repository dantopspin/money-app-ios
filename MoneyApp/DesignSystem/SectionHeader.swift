import SwiftUI

/// Header for blocks on the scrolling Today page (lists use system section headers).
struct SectionHeader: View {
    let title: LocalizedStringResource
    var detail: LocalizedStringResource?

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(title)
                .font(.sectionTitle)
                .accessibilityAddTraits(.isHeader)
            Spacer()
            if let detail {
                Text(detail)
                    .font(.rowDetail)
                    .foregroundStyle(Palette.iron)
            }
        }
    }
}
