import SwiftUI

/// Settings rows: aligned purple icons without a background; explicit status styles may retain a tile.
struct SettingsRowLabelStyle: LabelStyle {
    var tile: Color = .clear
    var tint: Color = Palette.violetText
    @ScaledMetric(relativeTo: .body) private var size: CGFloat = 36

    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 12) {
            configuration.icon
                .foregroundStyle(tint)
                .frame(width: size, height: size)
                .background(tile, in: .rect(cornerRadius: Metrics.chipRadius + 2))
                .accessibilityHidden(true)
            configuration.title
                .font(.medeo(17, relativeTo: .body))
        }
    }
}

extension LabelStyle where Self == SettingsRowLabelStyle {
    static var settingsRow: SettingsRowLabelStyle { SettingsRowLabelStyle() }
}

/// A row with an icon tile, a title and its value in grey on the right.
struct SettingsValueRow: View {
    let icon: String
    let title: LocalizedStringResource
    let value: String
    /// Set on a row that opens something, so it reads as a way in rather than a label.
    var showsChevron = false

    var body: some View {
        HStack {
            Label { Text(title) } icon: { Image.app(icon) }
                .labelStyle(.settingsRow)
            Spacer(minLength: 8)
            Text(value)
                .font(.medeo(17, relativeTo: .body))
                .foregroundStyle(Palette.iron)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
            if showsChevron {
                Image.app("chevron.right")
                    .font(.medeo(13, weight: .semibold, relativeTo: .footnote))
                    .foregroundStyle(Palette.ash)
                    .accessibilityHidden(true)
            }
        }
        .accessibilityElement(children: .combine)
    }
}

/// The board's section titles: 20 pt, ink, sentence case.
struct SettingsHeader: View {
    let title: LocalizedStringResource

    init(_ title: LocalizedStringResource) {
        self.title = title
    }

    var body: some View {
        Text(title)
            .font(.sectionTitle)
            .foregroundStyle(Palette.ink)
            .textCase(nil)
            .padding(.leading, -8)
            .accessibilityAddTraits(.isHeader)
    }
}
