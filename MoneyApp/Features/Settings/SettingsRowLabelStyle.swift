import SwiftUI

/// Settings rows: the icon on a small bone tile, then the title, as in the canvas.
struct SettingsRowLabelStyle: LabelStyle {
    @ScaledMetric(relativeTo: .body) private var tile: CGFloat = 32

    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 12) {
            configuration.icon
                .foregroundStyle(Palette.ink)
                .frame(width: tile, height: tile)
                .background(Palette.bone, in: .rect(cornerRadius: Metrics.chipRadius))
                .accessibilityHidden(true)
            configuration.title
        }
    }
}

extension LabelStyle where Self == SettingsRowLabelStyle {
    static var settingsRow: SettingsRowLabelStyle { SettingsRowLabelStyle() }
}
