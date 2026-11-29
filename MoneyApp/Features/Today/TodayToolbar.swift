import SwiftUI

/// Profile (Settings) on the leading side; Check list with its count on the trailing side.
/// System toolbar items get Liquid Glass and adapt to iPhone Duo's vertical bar.
struct TodayToolbar: ToolbarContent {
    let checkCount: Int
    let openSettings: @MainActor () -> Void
    let openCheckList: @MainActor () -> Void

    var body: some ToolbarContent {
        ToolbarItem(placement: .topBarLeading) {
            Button("Settings", systemImage: "person.crop.circle", action: openSettings)
        }

        ToolbarItem(placement: .topBarTrailing) {
            Button("Check list", systemImage: "tray", action: openCheckList)
                .accessibilityValue(Text("\(checkCount) to check"))
        }
        .badge(checkCount)
    }
}
