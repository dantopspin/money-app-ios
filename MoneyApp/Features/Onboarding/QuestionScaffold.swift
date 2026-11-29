import SwiftUI

/// Big question, optional hint, scrolling answers. Scrolls so it still works
/// on an iPhone SE, at large text sizes and on iPhone Duo's short outer display.
struct QuestionScaffold<Content: View>: View {
    let title: LocalizedStringResource
    let subtitle: LocalizedStringResource?
    @ViewBuilder let content: Content

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                VStack(alignment: .leading, spacing: 8) {
                    Text(title)
                        .font(.questionTitle)
                        .lineHeight(.multiple(factor: 1.1))
                        .accessibilityAddTraits(.isHeader)
                    if let subtitle {
                        Text(subtitle)
                            .font(.rowDetail)
                            .foregroundStyle(.secondary)
                    }
                }
                content
            }
            .padding(.horizontal)
            .padding(.top, 12)
            .padding(.bottom, 24)
        }
        .scrollBounceBehavior(.basedOnSize)
        .softTopEdge()
    }
}
