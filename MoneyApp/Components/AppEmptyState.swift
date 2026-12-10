import SwiftUI

/// A quiet, localized empty state. Hosts retain navigation, scrolling, privacy and
/// permission checks; this view never interprets or mutates financial data.
struct AppEmptyState<Actions: View>: View {
    let title: LocalizedStringResource
    let description: LocalizedStringResource
    let symbol: String
    @ViewBuilder let actions: () -> Actions

    var body: some View {
        VStack(spacing: Metrics.rowSpacing) {
            Image.app(symbol)
                .font(.title2)
                .foregroundStyle(Palette.violetText)
                .frame(width: Metrics.primaryButtonHeight, height: Metrics.primaryButtonHeight)
                .background(Palette.lavender, in: .rect(cornerRadius: Metrics.tileRadius))
                .accessibilityHidden(true)
            VStack(spacing: Metrics.rowTextSpacing) {
                Text(title)
                    .font(.sectionTitle)
                    .foregroundStyle(Palette.ink)
                    .accessibilityAddTraits(.isHeader)
                Text(description)
                    .font(.rowDetail)
                    .foregroundStyle(Palette.iron)
                    .readingLineHeight(Metrics.readingLineHeight)
            }
            .multilineTextAlignment(.center)
            .fixedSize(horizontal: false, vertical: true)
            actions()
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, Metrics.groupedVertical)
        .padding(.horizontal, Metrics.groupedHorizontal)
    }
}

extension AppEmptyState where Actions == EmptyView {
    init(title: LocalizedStringResource, description: LocalizedStringResource, symbol: String) {
        self.init(title: title, description: description, symbol: symbol) { EmptyView() }
    }
}

/// Match existing empty-state buttons, including their native feedback and tap target.
struct EmptyStateAction: View {
    let title: LocalizedStringResource
    let action: () -> Void

    var body: some View {
        Button(action: action) { Text(title) }
            .koppiGlassButton()
            .frame(minHeight: Metrics.minTapTarget)
    }
}
